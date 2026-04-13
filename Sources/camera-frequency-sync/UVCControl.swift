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
enum PowerlineFrequency: UInt8, CaseIterable, Sendable {
    case disabled = 0
    case hz50 = 1
    case hz60 = 2
    case auto = 3

    var displayName: String {
        switch self {
        case .disabled: return "Disabled"
        case .hz50: return "50Hz"
        case .hz60: return "60Hz"
        case .auto: return "Auto"
        }
    }

    /// User-selectable modes (excludes disabled)
    static var selectableCases: [PowerlineFrequency] {
        [.hz50, .hz60, .auto]
    }
}

// MARK: - UVC Camera

/// Represents a UVC camera device with its current state
struct UVCCamera: @unchecked Sendable {
    let name: String
    let vendorID: Int
    let productID: Int
    let locationID: Int
    let service: io_service_t

    var displayID: String {
        "VID:0x\(String(vendorID, radix: 16, uppercase: true)) PID:0x\(String(productID, radix: 16, uppercase: true))"
    }
}

/// Result of applying a frequency to a camera
struct CameraApplyResult: Sendable {
    let cameraName: String
    let success: Bool
    let currentFrequency: PowerlineFrequency?
    let message: String
}

// MARK: - UVC Camera Control

/// Set the powerline frequency on a UVC camera via IOKit USB
func setPowerlineFrequency(camera: UVCCamera, frequency: PowerlineFrequency) -> CameraApplyResult {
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
        return CameraApplyResult(
            cameraName: camera.name, success: false, currentFrequency: nil,
            message: "Failed to create plugin interface (\(kr))")
    }

    defer {
        let _ = pluginInterface.pointee?.pointee.Release(pluginInterface)
    }

    var deviceInterfacePtr: UnsafeMutableRawPointer?
    let deviceInterfaceID = CIOUSBKit_GetDeviceInterfaceID650()?.takeUnretainedValue()
    let result = pluginInterface.pointee?.pointee.QueryInterface(
        pluginInterface,
        CFUUIDGetUUIDBytes(deviceInterfaceID!),
        &deviceInterfacePtr
    )

    guard result == S_OK, let deviceInterfacePtr = deviceInterfacePtr else {
        return CameraApplyResult(
            cameraName: camera.name, success: false, currentFrequency: nil,
            message: "Failed to get USB device interface")
    }

    let deviceInterface = deviceInterfacePtr.assumingMemoryBound(
        to: UnsafeMutablePointer<IOUSBDeviceInterface650>.self
    )

    defer {
        let _ = deviceInterface.pointee.pointee.Release(deviceInterface)
    }

    let openResult = deviceInterface.pointee.pointee.USBDeviceOpen(deviceInterface)
    guard openResult == KERN_SUCCESS || openResult == kIOReturnExclusiveAccess else {
        return CameraApplyResult(
            cameraName: camera.name, success: false, currentFrequency: nil,
            message: "Failed to open USB device (\(String(format: "0x%08x", openResult)))")
    }

    let deviceOpened = openResult == KERN_SUCCESS
    defer {
        if deviceOpened {
            let _ = deviceInterface.pointee.pointee.USBDeviceClose(deviceInterface)
        }
    }

    // Try common processing unit IDs (2 is most common, then 3, then 1)
    for unitID in [UInt8(2), UInt8(3), UInt8(1)] {
        if let currentRaw = uvcGetPowerlineFrequency(
            deviceInterface: deviceInterface, unitID: unitID, interfaceNumber: 0
        ) {
            let current = PowerlineFrequency(rawValue: currentRaw) ?? .disabled

            if current == frequency {
                return CameraApplyResult(
                    cameraName: camera.name, success: true, currentFrequency: current,
                    message: "Already set to \(frequency.displayName)")
            }

            if uvcSetControl(
                deviceInterface: deviceInterface,
                unitID: unitID,
                interfaceNumber: 0,
                selector: UVC_PU_POWER_LINE_FREQUENCY_CONTROL,
                value: frequency.rawValue
            ) {
                let newRaw = uvcGetPowerlineFrequency(
                    deviceInterface: deviceInterface, unitID: unitID, interfaceNumber: 0
                )
                let newFreq = newRaw.flatMap { PowerlineFrequency(rawValue: $0) } ?? frequency
                let ok = newRaw == frequency.rawValue
                return CameraApplyResult(
                    cameraName: camera.name, success: ok, currentFrequency: newFreq,
                    message: ok ? "Set to \(frequency.displayName)" : "Set command sent but readback is \(newFreq.displayName)")
            } else {
                return CameraApplyResult(
                    cameraName: camera.name, success: false, currentFrequency: current,
                    message: "Camera may not support \(frequency.displayName)")
            }
        }
    }

    return CameraApplyResult(
        cameraName: camera.name, success: false, currentFrequency: nil,
        message: "No working processing unit found")
}

/// Read current powerline frequency from a camera (returns the raw UVC value)
func readPowerlineFrequency(camera: UVCCamera) -> PowerlineFrequency? {
    var score: Int32 = 0
    var pluginInterface: UnsafeMutablePointer<UnsafeMutablePointer<IOCFPlugInInterface>?>?

    let kr = IOCreatePlugInInterfaceForService(
        camera.service,
        CIOUSBKit_GetDeviceUserClientTypeID()?.takeUnretainedValue(),
        CIOUSBKit_GetCFPlugInInterfaceID()?.takeUnretainedValue(),
        &pluginInterface,
        &score
    )

    guard kr == KERN_SUCCESS, let pluginInterface = pluginInterface else { return nil }
    defer { let _ = pluginInterface.pointee?.pointee.Release(pluginInterface) }

    var deviceInterfacePtr: UnsafeMutableRawPointer?
    let deviceInterfaceID = CIOUSBKit_GetDeviceInterfaceID650()?.takeUnretainedValue()
    let result = pluginInterface.pointee?.pointee.QueryInterface(
        pluginInterface,
        CFUUIDGetUUIDBytes(deviceInterfaceID!),
        &deviceInterfacePtr
    )

    guard result == S_OK, let deviceInterfacePtr = deviceInterfacePtr else { return nil }

    let deviceInterface = deviceInterfacePtr.assumingMemoryBound(
        to: UnsafeMutablePointer<IOUSBDeviceInterface650>.self
    )
    defer { let _ = deviceInterface.pointee.pointee.Release(deviceInterface) }

    let openResult = deviceInterface.pointee.pointee.USBDeviceOpen(deviceInterface)
    guard openResult == KERN_SUCCESS || openResult == kIOReturnExclusiveAccess else { return nil }
    let deviceOpened = openResult == KERN_SUCCESS
    defer {
        if deviceOpened {
            let _ = deviceInterface.pointee.pointee.USBDeviceClose(deviceInterface)
        }
    }

    for unitID in [UInt8(2), UInt8(3), UInt8(1)] {
        if let raw = uvcGetPowerlineFrequency(
            deviceInterface: deviceInterface, unitID: unitID, interfaceNumber: 0
        ) {
            return PowerlineFrequency(rawValue: raw)
        }
    }
    return nil
}

// MARK: - Low-level UVC USB requests

func uvcGetPowerlineFrequency(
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
    guard kr == KERN_SUCCESS else { return nil }
    return value.pointee
}

func uvcSetControl(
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

// MARK: - Camera Discovery

/// Find all connected UVC cameras
func findUVCCameras() -> [UVCCamera] {
    var cameras: [UVCCamera] = []

    let matchingDict = IOServiceMatching(kIOUSBDeviceClassName)
    var iterator: io_iterator_t = 0

    let kr = IOServiceGetMatchingServices(kIOMainPortDefault, matchingDict, &iterator)
    guard kr == KERN_SUCCESS else { return cameras }
    defer { IOObjectRelease(iterator) }

    var service = IOIteratorNext(iterator)
    while service != 0 {
        defer { service = IOIteratorNext(iterator) }

        let name = getStringProperty(service: service, key: "USB Product Name")
            ?? getStringProperty(service: service, key: kUSBProductString as String)
            ?? "Unknown USB Device"

        let vendorID = getIntProperty(service: service, key: kUSBVendorID as String)
        let productID = getIntProperty(service: service, key: kUSBProductID as String)
        let locationID = getIntProperty(service: service, key: kUSBDevicePropertyLocationID as String)
        let deviceClass = getIntProperty(service: service, key: kUSBDeviceClass as String)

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
        if interfaceClass == 0x0E { return true }

        var grandchildIterator: io_iterator_t = 0
        if IORegistryEntryGetChildIterator(child, kIOServicePlane, &grandchildIterator) == KERN_SUCCESS {
            defer { IOObjectRelease(grandchildIterator) }
            var grandchild = IOIteratorNext(grandchildIterator)
            while grandchild != 0 {
                defer {
                    IOObjectRelease(grandchild)
                    grandchild = IOIteratorNext(grandchildIterator)
                }
                if getIntProperty(service: grandchild, key: kUSBInterfaceClass as String) == 0x0E {
                    return true
                }
            }
        }
    }
    return false
}

// MARK: - IOKit helpers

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
