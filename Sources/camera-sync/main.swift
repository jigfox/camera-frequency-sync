import Foundation
import IOKit
import IOKit.usb
import CIOUSBKit

// MARK: - UVC Constants

/// UVC class-specific request codes
let UVC_SET_CUR: UInt8 = 0x01
let UVC_GET_CUR: UInt8 = 0x81

/// UVC Processing Unit control selectors
let UVC_PU_POWER_LINE_FREQUENCY_CONTROL: UInt16 = 0x05

/// bmRequestType for UVC class-specific interface requests
let UVC_REQUEST_TYPE_SET: UInt8 = 0x21  // Host-to-device, Class, Interface
let UVC_REQUEST_TYPE_GET: UInt8 = 0xA1  // Device-to-host, Class, Interface

/// Power line frequency values
let POWERLINE_DISABLED: UInt8 = 0
let POWERLINE_50HZ: UInt8 = 1
let POWERLINE_60HZ: UInt8 = 2
let POWERLINE_AUTO: UInt8 = 3

// MARK: - UVC Camera Control

/// Represents a UVC camera device
struct UVCCamera: @unchecked Sendable {
    let name: String
    let vendorID: Int
    let productID: Int
    let locationID: Int
    let service: io_service_t
}

/// Set the powerline frequency on a UVC camera via IOKit USB
func setPowerlineFrequency(camera: UVCCamera, frequency: UInt8) -> Bool {
    var score: Int32 = 0
    var pluginInterface: UnsafeMutablePointer<UnsafeMutablePointer<IOCFPlugInInterface>?>?

    let kr = IOCreatePlugInInterfaceForService(
        camera.service,
        CIOUSBKit_GetDeviceUserClientTypeID()?.takeUnretainedValue(),
        CIOUSBKit_GetCFPlugInInterfaceID()?.takeUnretainedValue(),
        &pluginInterface,
        &score
    )

    guard kr == KERN_SUCCESS, let pluginInterface = pluginInterface else {
        log("  Failed to create plugin interface for \(camera.name): \(kr)")
        return false
    }

    defer {
        let _ = pluginInterface.pointee?.pointee.Release(pluginInterface)
    }

    // Query for the USB device interface
    var deviceInterfacePtr: UnsafeMutableRawPointer?
    let deviceInterfaceID = CIOUSBKit_GetDeviceInterfaceID650()?.takeUnretainedValue()
    let result = pluginInterface.pointee?.pointee.QueryInterface(
            pluginInterface,
            CFUUIDGetUUIDBytes(deviceInterfaceID!),
            &deviceInterfacePtr
        )

    guard result == S_OK, let deviceInterfacePtr = deviceInterfacePtr else {
        log("  Failed to get USB device interface for \(camera.name)")
        return false
    }

    let deviceInterface = deviceInterfacePtr.assumingMemoryBound(
        to: UnsafeMutablePointer<IOUSBDeviceInterface650>.self
    )

    defer {
        let _ = deviceInterface.pointee.pointee.Release(deviceInterface)
    }

    // Open the device
    let openResult = deviceInterface.pointee.pointee.USBDeviceOpen(deviceInterface)
    guard openResult == KERN_SUCCESS || openResult == kIOReturnExclusiveAccess else {
        log("  Failed to open USB device \(camera.name): \(String(format: "0x%08x", openResult))")
        return false
    }

    let deviceOpened = openResult == KERN_SUCCESS
    defer {
        if deviceOpened {
            let _ = deviceInterface.pointee.pointee.USBDeviceClose(deviceInterface)
        }
    }

    // Try common processing unit IDs (2 is most common, then 3, then 1)
    for unitID in [UInt8(2), UInt8(3), UInt8(1)] {
        if let currentValue = getPowerlineFrequency(
            deviceInterface: deviceInterface, unitID: unitID, interfaceNumber: 0
        ) {
            log("  Current powerline frequency: \(powerlineFrequencyName(currentValue)) (unit ID: \(unitID))")

            if currentValue == frequency {
                log("  Already set to \(powerlineFrequencyName(frequency)), no change needed")
                return true
            }

            if sendUVCSetControl(
                deviceInterface: deviceInterface,
                unitID: unitID,
                interfaceNumber: 0,
                selector: UVC_PU_POWER_LINE_FREQUENCY_CONTROL,
                value: frequency
            ) {
                if let newValue = getPowerlineFrequency(
                    deviceInterface: deviceInterface, unitID: unitID, interfaceNumber: 0
                ) {
                    log("  Powerline frequency now: \(powerlineFrequencyName(newValue))")
                    return newValue == frequency
                }
                return true
            } else {
                log("  Failed to set \(powerlineFrequencyName(frequency)) - camera may not support this mode")
                return false
            }
        }
    }

    log("  Could not find working processing unit ID for \(camera.name)")
    return false
}

/// Get current powerline frequency
func getPowerlineFrequency(
    deviceInterface: UnsafeMutablePointer<UnsafeMutablePointer<IOUSBDeviceInterface650>>,
    unitID: UInt8,
    interfaceNumber: UInt8
) -> UInt8? {
    let value = UnsafeMutablePointer<UInt8>.allocate(capacity: 1)
    defer { value.deallocate() }
    value.pointee = 0

    var request = IOUSBDevRequest(
        bmRequestType: UVC_REQUEST_TYPE_GET,
        bRequest: UVC_GET_CUR,
        wValue: UInt16(UVC_PU_POWER_LINE_FREQUENCY_CONTROL) << 8,
        wIndex: UInt16(unitID) << 8 | UInt16(interfaceNumber),
        wLength: 1,
        pData: value,
        wLenDone: 0
    )

    let kr = deviceInterface.pointee.pointee.DeviceRequest(deviceInterface, &request)
    guard kr == KERN_SUCCESS else {
        return nil
    }

    return value.pointee
}

/// Send a UVC SET_CUR control request
func sendUVCSetControl(
    deviceInterface: UnsafeMutablePointer<UnsafeMutablePointer<IOUSBDeviceInterface650>>,
    unitID: UInt8,
    interfaceNumber: UInt8,
    selector: UInt16,
    value: UInt8
) -> Bool {
    let data = UnsafeMutablePointer<UInt8>.allocate(capacity: 1)
    defer { data.deallocate() }
    data.pointee = value

    var request = IOUSBDevRequest(
        bmRequestType: UVC_REQUEST_TYPE_SET,
        bRequest: UVC_SET_CUR,
        wValue: selector << 8,
        wIndex: UInt16(unitID) << 8 | UInt16(interfaceNumber),
        wLength: 1,
        pData: data,
        wLenDone: 0
    )

    let kr = deviceInterface.pointee.pointee.DeviceRequest(deviceInterface, &request)
    return kr == KERN_SUCCESS
}

func powerlineFrequencyName(_ value: UInt8) -> String {
    switch value {
    case 0: return "Disabled"
    case 1: return "50Hz"
    case 2: return "60Hz"
    case 3: return "Auto"
    default: return "Unknown (\(value))"
    }
}

// MARK: - Camera Discovery

/// Find all connected UVC cameras
func findUVCCameras() -> [UVCCamera] {
    var cameras: [UVCCamera] = []

    let matchingDict = IOServiceMatching(kIOUSBDeviceClassName)
    var iterator: io_iterator_t = 0

    let kr = IOServiceGetMatchingServices(kIOMainPortDefault, matchingDict, &iterator)
    guard kr == KERN_SUCCESS else {
        log("Failed to get matching services: \(kr)")
        return cameras
    }
    defer { IOObjectRelease(iterator) }

    var service = IOIteratorNext(iterator)
    while service != 0 {
        defer {
            service = IOIteratorNext(iterator)
        }

        let name = getStringProperty(service: service, key: "USB Product Name")
            ?? getStringProperty(service: service, key: kUSBProductString as String)
            ?? "Unknown USB Device"

        let vendorID = getIntProperty(service: service, key: kUSBVendorID as String)
        let productID = getIntProperty(service: service, key: kUSBProductID as String)
        let locationID = getIntProperty(service: service, key: kUSBDevicePropertyLocationID as String)
        let deviceClass = getIntProperty(service: service, key: kUSBDeviceClass as String)

        // UVC cameras typically report as Video (0x0E), Miscellaneous (0xEF), or Composite (0x00)
        let isVideoDevice = deviceClass == 0x0E || deviceClass == 0xEF || deviceClass == 0x00

        if isVideoDevice && hasVideoInterface(service: service) {
            IOObjectRetain(service)
            cameras.append(UVCCamera(
                name: name,
                vendorID: vendorID,
                productID: productID,
                locationID: locationID,
                service: service
            ))
        }
    }

    return cameras
}

/// Check if a USB device has a Video Control interface (class 0x0E)
func hasVideoInterface(service: io_service_t) -> Bool {
    var childIterator: io_iterator_t = 0
    let kr = IORegistryEntryGetChildIterator(service, kIOServicePlane, &childIterator)
    guard kr == KERN_SUCCESS else { return false }
    defer { IOObjectRelease(childIterator) }

    var child = IOIteratorNext(childIterator)
    while child != 0 {
        defer {
            IOObjectRelease(child)
            child = IOIteratorNext(childIterator)
        }

        let interfaceClass = getIntProperty(service: child, key: kUSBInterfaceClass as String)
        if interfaceClass == 0x0E {
            return true
        }

        // Check grandchildren (configuration -> interface)
        var grandchildIterator: io_iterator_t = 0
        if IORegistryEntryGetChildIterator(child, kIOServicePlane, &grandchildIterator) == KERN_SUCCESS {
            defer { IOObjectRelease(grandchildIterator) }
            var grandchild = IOIteratorNext(grandchildIterator)
            while grandchild != 0 {
                defer {
                    IOObjectRelease(grandchild)
                    grandchild = IOIteratorNext(grandchildIterator)
                }
                let gcInterfaceClass = getIntProperty(service: grandchild, key: kUSBInterfaceClass as String)
                if gcInterfaceClass == 0x0E {
                    return true
                }
            }
        }
    }

    return false
}

func getStringProperty(service: io_service_t, key: String) -> String? {
    guard let value = IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0) else {
        return nil
    }
    return value.takeRetainedValue() as? String
}

func getIntProperty(service: io_service_t, key: String) -> Int {
    guard let value = IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0) else {
        return 0
    }
    let cfValue = value.takeRetainedValue()
    if let number = cfValue as? NSNumber {
        return number.intValue
    }
    return 0
}

// MARK: - USB Device Monitoring

/// Monitors USB bus for new device connections
final class USBMonitor: @unchecked Sendable {
    private var notificationPort: IONotificationPortRef?
    private var addedIterator: io_iterator_t = 0
    private let frequency: UInt8

    init(frequency: UInt8) {
        self.frequency = frequency
    }

    func startMonitoring() {
        notificationPort = IONotificationPortCreate(kIOMainPortDefault)
        guard let notificationPort = notificationPort else {
            log("Failed to create notification port")
            return
        }

        let runLoopSource = IONotificationPortGetRunLoopSource(notificationPort).takeUnretainedValue()
        CFRunLoopAddSource(CFRunLoopGetCurrent(), runLoopSource, .defaultMode)

        let matchingDict = IOServiceMatching(kIOUSBDeviceClassName)
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()

        let kr = IOServiceAddMatchingNotification(
            notificationPort,
            kIOFirstMatchNotification,
            matchingDict,
            usbDeviceConnected,
            selfPtr,
            &addedIterator
        )

        guard kr == KERN_SUCCESS else {
            log("Failed to add matching notification: \(kr)")
            return
        }

        // Drain the initial iterator (required to arm the notification)
        drainIterator(addedIterator)

        log("USB monitoring active - watching for new camera connections...")
    }

    func handleNewDevice(_ iterator: io_iterator_t) {
        drainIterator(iterator)
        // Delay to let the device fully enumerate
        DispatchQueue.global().asyncAfter(deadline: .now() + 2.0) { [self] in
            self.scanAndApply()
        }
    }

    func scanAndApply() {
        let cameras = findUVCCameras()
        if cameras.isEmpty {
            log("No UVC cameras found")
            return
        }

        log("Found \(cameras.count) camera(s)")
        for camera in cameras {
            log("  Camera: \(camera.name) (VID:0x\(String(camera.vendorID, radix: 16, uppercase: true)) PID:0x\(String(camera.productID, radix: 16, uppercase: true)))")
            let success = setPowerlineFrequency(camera: camera, frequency: self.frequency)
            if success {
                log("  -> Set to \(powerlineFrequencyName(self.frequency))")
            } else {
                log("  -> Failed to set powerline frequency")
            }
            IOObjectRelease(camera.service)
        }
    }

    private func drainIterator(_ iterator: io_iterator_t) {
        var service = IOIteratorNext(iterator)
        while service != 0 {
            IOObjectRelease(service)
            service = IOIteratorNext(iterator)
        }
    }
}

/// C callback for USB device connection notifications
private func usbDeviceConnected(refcon: UnsafeMutableRawPointer?, iterator: io_iterator_t) {
    guard let refcon = refcon else { return }
    let monitor = Unmanaged<USBMonitor>.fromOpaque(refcon).takeUnretainedValue()
    monitor.handleNewDevice(iterator)
}

// MARK: - Logging

func log(_ message: String) {
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
    let timestamp = formatter.string(from: Date())
    print("[\(timestamp)] \(message)")
    fflush(stdout)
}

// MARK: - Locale-based Frequency Detection

/// Countries that use 60Hz power grid
/// Source: https://en.wikipedia.org/wiki/Mains_electricity_by_country
let countries60Hz: Set<String> = [
    // North America
    "US", "CA", "MX",
    // Central America & Caribbean
    "AG", "AI", "AN", "AW", "BB", "BM", "BS", "BZ", "CR", "CU", "DM", "DO",
    "GD", "GT", "HN", "HT", "JM", "KN", "KY", "LC", "MS", "NI", "PA", "PR",
    "SV", "TC", "TT", "VC", "VG", "VI",
    // South America (60Hz countries)
    "BR", "CO", "EC", "GY", "PE", "SR", "VE",
    // Asia
    "KR", "PH", "SA", "TW",
    // Pacific
    "AS", "FM", "GU", "MH", "MP", "PW", "UM",
]

/// Detect powerline frequency based on the system's region setting
func detectPowerlineFrequency() -> UInt8 {
    let regionCode: String?
    if #available(macOS 13, *) {
        regionCode = Locale.current.region?.identifier
    } else {
        regionCode = Locale.current.regionCode
    }

    guard let region = regionCode?.uppercased() else {
        log("Could not determine system region, defaulting to 50Hz")
        return POWERLINE_50HZ
    }

    // Japan is special: 50Hz in eastern Japan, 60Hz in western Japan.
    // Default to 50Hz since we can't determine the specific area.
    if region == "JP" {
        log("Region: JP (Japan uses mixed 50/60Hz, defaulting to 50Hz)")
        return POWERLINE_50HZ
    }

    if countries60Hz.contains(region) {
        log("Region: \(region) -> 60Hz")
        return POWERLINE_60HZ
    } else {
        log("Region: \(region) -> 50Hz")
        return POWERLINE_50HZ
    }
}

// MARK: - CLI Argument Parsing

func printUsage() {
    let usage = """
    camera-sync - Automatically set powerline frequency on UVC cameras

    Usage: camera-sync [--frequency <value>] [--help]

    Options:
      --frequency <value>  Set powerline frequency mode:
                             auto    - UVC auto-detect (camera handles it)
                             detect  - Detect from system region (default)
                             50      - Force 50Hz
                             60      - Force 60Hz
      --help               Show this help message

    Without --frequency, the powerline frequency is detected from your
    system's region setting (System Settings > General > Language & Region).

    Examples:
      camera-sync                    # Auto-detect from region
      camera-sync --frequency auto   # Let cameras auto-detect
      camera-sync --frequency 50     # Force 50Hz
      camera-sync --frequency 60     # Force 60Hz
    """
    print(usage)
}

func parseArguments() -> UInt8? {
    let args = CommandLine.arguments

    if args.contains("--help") || args.contains("-h") {
        printUsage()
        exit(0)
    }

    guard let flagIndex = args.firstIndex(of: "--frequency") else {
        // No flag provided: detect from locale
        return nil
    }

    let valueIndex = args.index(after: flagIndex)
    guard valueIndex < args.count else {
        fputs("Error: --frequency requires a value (auto, detect, 50, or 60)\n", stderr)
        exit(1)
    }

    switch args[valueIndex].lowercased() {
    case "auto":
        return POWERLINE_AUTO
    case "detect":
        return nil  // Will detect from locale
    case "50":
        return POWERLINE_50HZ
    case "60":
        return POWERLINE_60HZ
    default:
        fputs("Error: invalid frequency '\(args[valueIndex])'. Use auto, detect, 50, or 60.\n", stderr)
        exit(1)
    }
}

// MARK: - Main

log("camera-sync v1.1.0")

let frequency: UInt8
if let explicit = parseArguments() {
    frequency = explicit
    log("Powerline frequency: \(powerlineFrequencyName(frequency)) (from --frequency flag)")
} else {
    frequency = detectPowerlineFrequency()
    log("Powerline frequency: \(powerlineFrequencyName(frequency)) (detected from system region)")
}
log("")

let monitor = USBMonitor(frequency: frequency)

// Initial scan of connected cameras
log("Scanning for connected cameras...")
monitor.scanAndApply()
log("")

// Start monitoring for new connections
monitor.startMonitoring()

// Run the event loop forever
log("Daemon running (Ctrl+C to stop)")
CFRunLoopRun()
