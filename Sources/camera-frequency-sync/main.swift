import Foundation
import AppKit

// MARK: - Logging

func log(_ message: String) {
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
    let timestamp = formatter.string(from: Date())
    print("[\(timestamp)] \(message)")
    fflush(stdout)
}

// MARK: - CLI Argument Parsing

struct CLIOptions {
    var headless: Bool = false
    var frequencyOverride: String? = nil  // "50", "60", "auto", "detect", or nil
    var showHelp: Bool = false
}

func printUsage() {
    let usage = """
    camera-frequency-sync - Automatically set powerline frequency on UVC cameras

    Usage: camera-frequency-sync [options]

    Options:
      --frequency <value>  Set powerline frequency mode:
                             auto    - UVC auto-detect (camera handles it)
                             detect  - Detect from system region (default)
                             50      - Force 50Hz
                             60      - Force 60Hz
      --headless           Run as a background daemon (no menu bar icon)
      --help               Show this help message

    By default, camera-frequency-sync runs as a menu bar app. The powerline frequency
    is detected from your system region (System Settings > General >
    Language & Region).

    Examples:
      camera-frequency-sync                        # Menu bar app, auto-detect region
      camera-frequency-sync --headless             # Headless daemon, auto-detect region
      camera-frequency-sync --frequency 50         # Menu bar app, force 50Hz
      camera-frequency-sync --headless --frequency auto  # Headless, UVC auto mode
    """
    print(usage)
}

func parseArguments() -> CLIOptions {
    let args = CommandLine.arguments
    var options = CLIOptions()

    if args.contains("--help") || args.contains("-h") {
        options.showHelp = true
        return options
    }

    options.headless = args.contains("--headless")

    if let flagIndex = args.firstIndex(of: "--frequency") {
        let valueIndex = args.index(after: flagIndex)
        guard valueIndex < args.count else {
            fputs("Error: --frequency requires a value (auto, detect, 50, or 60)\n", stderr)
            exit(1)
        }
        let val = args[valueIndex].lowercased()
        guard ["auto", "detect", "50", "60"].contains(val) else {
            fputs("Error: invalid frequency '\(args[valueIndex])'. Use auto, detect, 50, or 60.\n", stderr)
            exit(1)
        }
        options.frequencyOverride = val
    }

    return options
}


// MARK: - Headless Mode

func runHeadless(frequency: PowerlineFrequency) {
    let monitor = USBMonitor(frequency: frequency)

    log("Scanning for connected cameras...")
    monitor.scanAndApply()
    log("")

    monitor.startMonitoring()

    log("Daemon running in headless mode (Ctrl+C to stop)")
    CFRunLoopRun()
}

// MARK: - GUI Mode

@MainActor
func runGUI(frequency: PowerlineFrequency, detectedLabel: String) {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)  // No dock icon

    let monitor = USBMonitor(frequency: frequency)
    let delegate = AppDelegate(monitor: monitor, detectedFrequencyLabel: detectedLabel)
    app.delegate = delegate

    log("Running as menu bar app")
    app.run()
}

// MARK: - Main

let options = parseArguments()

if options.showHelp {
    printUsage()
    exit(0)
}

log("camera-frequency-sync v2.0.0")

// Compute the detected label for the menu without redundant logging
let detectedFreq = detectPowerlineFrequency()
let detectedLabel = detectedFreq.displayName

// Use detected freq if that's what we resolved to, to avoid a second detection call
let effectiveFrequency: PowerlineFrequency
let effectiveSource: String

if let override = options.frequencyOverride, override != "detect" {
    effectiveFrequency = resolveFrequencyPreference(override)
    effectiveSource = "--frequency flag"
} else if !options.headless, let saved = UserDefaults.standard.string(forKey: "selectedFrequency"), saved != "detect" {
    effectiveFrequency = resolveFrequencyPreference(saved)
    effectiveSource = "saved preference"
} else {
    effectiveFrequency = detectedFreq
    effectiveSource = "system region"
}

log("Powerline frequency: \(effectiveFrequency.displayName) (\(effectiveSource))")
log("")

if options.headless {
    runHeadless(frequency: effectiveFrequency)
} else {
    MainActor.assumeIsolated {
        runGUI(frequency: effectiveFrequency, detectedLabel: detectedLabel)
    }
}
