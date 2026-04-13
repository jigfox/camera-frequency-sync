import Foundation
import IOKit

// MARK: - USB Device Monitoring

/// Monitors USB bus for new device connections and notifies via callback
final class USBMonitor: @unchecked Sendable {
    private var notificationPort: IONotificationPortRef?
    private var addedIterator: io_iterator_t = 0
    private(set) var frequency: PowerlineFrequency
    var onCamerasUpdated: (([CameraApplyResult]) -> Void)?

    init(frequency: PowerlineFrequency) {
        self.frequency = frequency
    }

    func updateFrequency(_ newFrequency: PowerlineFrequency) {
        self.frequency = newFrequency
        UserDefaults.standard.set(frequencyPreferenceString(newFrequency), forKey: "selectedFrequency")
        scanAndApply()
    }

    func startMonitoring() {
        notificationPort = IONotificationPortCreate(kIOMainPortDefault)
        guard let notificationPort = notificationPort else {
            log("Failed to create notification port")
            return
        }

        let runLoopSource = IONotificationPortGetRunLoopSource(notificationPort).takeUnretainedValue()
        CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .defaultMode)

        let matchingDict = IOServiceMatching(kIOUSBDeviceClassName)
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()

        let kr = IOServiceAddMatchingNotification(
            notificationPort,
            kIOFirstMatchNotification,
            matchingDict,
            usbDeviceConnectedCallback,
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
            DispatchQueue.main.async { [self] in
                self.onCamerasUpdated?([])
            }
            return
        }

        log("Found \(cameras.count) camera(s)")
        var results: [CameraApplyResult] = []
        for camera in cameras {
            log("  Camera: \(camera.name) (\(camera.displayID))")
            let result = setPowerlineFrequency(camera: camera, frequency: self.frequency)
            log("  -> \(result.message)")
            results.append(result)
            IOObjectRelease(camera.service)
        }

        DispatchQueue.main.async { [self] in
            self.onCamerasUpdated?(results)
        }
    }

    /// Read current state of all cameras without modifying them
    func scanCurrentState() -> [(camera: UVCCamera, frequency: PowerlineFrequency?)] {
        let cameras = findUVCCameras()
        var state: [(camera: UVCCamera, frequency: PowerlineFrequency?)] = []
        for camera in cameras {
            let freq = readPowerlineFrequency(camera: camera)
            state.append((camera: camera, frequency: freq))
            IOObjectRelease(camera.service)
        }
        return state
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
private func usbDeviceConnectedCallback(refcon: UnsafeMutableRawPointer?, iterator: io_iterator_t) {
    guard let refcon = refcon else { return }
    let monitor = Unmanaged<USBMonitor>.fromOpaque(refcon).takeUnretainedValue()
    monitor.handleNewDevice(iterator)
}

// MARK: - Helpers

func frequencyPreferenceString(_ freq: PowerlineFrequency) -> String {
    switch freq {
    case .hz50: return "50"
    case .hz60: return "60"
    case .auto: return "auto"
    case .disabled: return "detect"
    }
}
