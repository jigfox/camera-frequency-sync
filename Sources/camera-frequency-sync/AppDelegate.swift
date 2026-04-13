import AppKit
import ServiceManagement

// MARK: - Menu Bar App Delegate

final class AppDelegate: NSObject, NSApplicationDelegate, @unchecked Sendable {
    private var statusItem: NSStatusItem!
    private let monitor: USBMonitor
    private var lastResults: [CameraApplyResult] = []
    private var detectedFrequencyLabel: String  // e.g. "50Hz" from locale detection

    init(monitor: USBMonitor, detectedFrequencyLabel: String) {
        self.monitor = monitor
        self.detectedFrequencyLabel = detectedFrequencyLabel
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        if let button = statusItem.button {
            button.image = NSImage(
                systemSymbolName: "web.camera",
                accessibilityDescription: "Camera Frequency Sync"
            )
        }

        // Set up the monitor callback to rebuild menu on camera changes
        monitor.onCamerasUpdated = { [weak self] results in
            self?.lastResults = results
            self?.rebuildMenu()
        }

        rebuildMenu()

        // Initial scan
        monitor.scanAndApply()

        // Start USB monitoring
        monitor.startMonitoring()
    }

    // MARK: - Menu Building

    private func rebuildMenu() {
        let menu = NSMenu()

        // Header
        let headerItem = NSMenuItem(title: "Camera Frequency Sync", action: nil, keyEquivalent: "")
        headerItem.isEnabled = false
        if let font = NSFont.boldSystemFont(ofSize: 13) as NSFont? {
            headerItem.attributedTitle = NSAttributedString(
                string: "Camera Frequency Sync",
                attributes: [.font: font]
            )
        }
        menu.addItem(headerItem)
        menu.addItem(NSMenuItem.separator())

        // Connected cameras section
        if lastResults.isEmpty {
            let noCamItem = NSMenuItem(title: "No cameras detected", action: nil, keyEquivalent: "")
            noCamItem.isEnabled = false
            menu.addItem(noCamItem)
        } else {
            let camerasLabel = NSMenuItem(title: "Cameras", action: nil, keyEquivalent: "")
            camerasLabel.isEnabled = false
            menu.addItem(camerasLabel)

            for result in lastResults {
                let freqStr = result.currentFrequency?.displayName ?? "Unknown"
                let icon = result.success ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                let item = NSMenuItem(
                    title: "  \(result.cameraName) — \(freqStr)",
                    action: nil,
                    keyEquivalent: ""
                )
                item.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil)
                item.image?.size = NSSize(width: 14, height: 14)
                if !result.success {
                    item.toolTip = result.message
                }
                menu.addItem(item)
            }
        }

        menu.addItem(NSMenuItem.separator())

        // Frequency submenu
        let freqLabel = NSMenuItem(title: "Frequency", action: nil, keyEquivalent: "")
        freqLabel.isEnabled = false
        menu.addItem(freqLabel)

        // "Detect" option
        let savedPref = UserDefaults.standard.string(forKey: "selectedFrequency") ?? "detect"
        let isDetect = savedPref == "detect"
        let detectItem = NSMenuItem(
            title: "  Detect (\(detectedFrequencyLabel))",
            action: #selector(selectDetect),
            keyEquivalent: ""
        )
        detectItem.target = self
        detectItem.state = isDetect ? .on : .off
        menu.addItem(detectItem)

        // 50Hz, 60Hz, Auto options
        for freq in PowerlineFrequency.selectableCases {
            let prefStr = frequencyPreferenceString(freq)
            let item = NSMenuItem(
                title: "  \(freq.displayName)",
                action: #selector(selectFrequency(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.tag = Int(freq.rawValue)
            item.state = (!isDetect && savedPref == prefStr) ? .on : .off
            menu.addItem(item)
        }

        menu.addItem(NSMenuItem.separator())

        // Rescan
        let rescanItem = NSMenuItem(title: "Rescan Cameras", action: #selector(rescanCameras), keyEquivalent: "r")
        rescanItem.target = self
        menu.addItem(rescanItem)

        menu.addItem(NSMenuItem.separator())

        // Launch at Login
        let launchItem = NSMenuItem(
            title: "Launch at Login",
            action: #selector(toggleLaunchAtLogin(_:)),
            keyEquivalent: ""
        )
        launchItem.target = self
        launchItem.state = isLaunchAtLoginEnabled() ? .on : .off
        menu.addItem(launchItem)

        menu.addItem(NSMenuItem.separator())

        // Quit
        let quitItem = NSMenuItem(title: "Quit", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    // MARK: - Actions

    @objc private func selectDetect() {
        UserDefaults.standard.set("detect", forKey: "selectedFrequency")
        let freq = detectPowerlineFrequency()
        detectedFrequencyLabel = freq.displayName
        monitor.updateFrequency(freq)
        // Override the saved pref back to "detect" since updateFrequency saves the explicit value
        UserDefaults.standard.set("detect", forKey: "selectedFrequency")
        rebuildMenu()
    }

    @objc private func selectFrequency(_ sender: NSMenuItem) {
        guard let freq = PowerlineFrequency(rawValue: UInt8(sender.tag)) else { return }
        monitor.updateFrequency(freq)
        rebuildMenu()
    }

    @objc private func rescanCameras() {
        monitor.scanAndApply()
    }

    @objc private func toggleLaunchAtLogin(_ sender: NSMenuItem) {
        if #available(macOS 13.0, *) {
            let service = SMAppService.mainApp
            do {
                if service.status == .enabled {
                    try service.unregister()
                    log("Unregistered from Login Items")
                } else {
                    try service.register()
                    log("Registered as Login Item")
                }
            } catch {
                log("Failed to toggle Login Item: \(error)")
            }
        } else {
            log("Launch at Login requires macOS 13+")
        }
        rebuildMenu()
    }

    @MainActor @objc private func quitApp() {
        NSApplication.shared.terminate(nil)
    }

    // MARK: - Helpers

    private func isLaunchAtLoginEnabled() -> Bool {
        if #available(macOS 13.0, *) {
            return SMAppService.mainApp.status == .enabled
        }
        return false
    }
}
