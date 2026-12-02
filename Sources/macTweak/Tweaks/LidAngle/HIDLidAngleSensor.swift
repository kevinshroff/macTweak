import Foundation
import IOKit.hid

/// Reads the MacBook lid angle sensor via IOHIDManager (ported from macOS-LidAngleSleep).
final class HIDLidAngleSensor {
    private var manager: IOHIDManager
    private var device: IOHIDDevice?

    init() {
        manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))

        let primaryMatch: [String: Any] = [
            kIOHIDVendorIDKey as String: 0x05AC,
            kIOHIDProductIDKey as String: 0x8104,
            kIOHIDDeviceUsagePageKey as String: 0x0020,
            kIOHIDDeviceUsageKey as String: 0x008A
        ]
        IOHIDManagerSetDeviceMatching(manager, primaryMatch as CFDictionary)
        self.device = findWorkingDevice()

        if self.device == nil {
            let relaxedMatch: [String: Any] = [
                kIOHIDVendorIDKey as String: 0x05AC,
                kIOHIDDeviceUsagePageKey as String: 0x0020,
                kIOHIDDeviceUsageKey as String: 0x008A
            ]
            IOHIDManagerSetDeviceMatching(manager, relaxedMatch as CFDictionary)
            self.device = findWorkingDevice()
        }

        if self.device == nil {
            let broadMatch: [String: Any] = [
                kIOHIDDeviceUsagePageKey as String: 0x0020,
                kIOHIDDeviceUsageKey as String: 0x008A
            ]
            IOHIDManagerSetDeviceMatching(manager, broadMatch as CFDictionary)
            self.device = findWorkingDevice()
        }

        if let d = self.device {
            _ = IOHIDDeviceOpen(d, IOOptionBits(kIOHIDOptionsTypeNone))
        }
    }

    deinit {
        if let d = device {
            IOHIDDeviceClose(d, IOOptionBits(kIOHIDOptionsTypeNone))
        }
        IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
    }

    var isAvailable: Bool { device != nil }

    func lidAngle() -> Double? {
        guard let d = device else { return nil }
        var report = [UInt8](repeating: 0, count: 8)
        var length: CFIndex = report.count
        let result = IOHIDDeviceGetReport(
            d,
            kIOHIDReportTypeFeature,
            CFIndex(1),
            &report,
            &length
        )

        if result == kIOReturnSuccess, length >= 3 {
            let low = UInt16(report[1])
            let high = UInt16(report[2]) << 8
            return Double(high | low)
        }
        return nil
    }

    private func findWorkingDevice() -> IOHIDDevice? {
        guard let devices = IOHIDManagerCopyDevices(manager) else { return nil }
        let count = CFSetGetCount(devices)
        var values = Array<UnsafeRawPointer?>(repeating: nil, count: count)
        CFSetGetValues(devices, &values)

        for i in 0..<count {
            if let raw = values[i] {
                let dev = unsafeBitCast(raw, to: IOHIDDevice.self)
                if IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess {
                    var test = [UInt8](repeating: 0, count: 8)
                    var len: CFIndex = test.count
                    let res = IOHIDDeviceGetReport(
                        dev,
                        kIOHIDReportTypeFeature,
                        CFIndex(1),
                        &test,
                        &len
                    )
                    IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone))
                    if res == kIOReturnSuccess, len >= 3 {
                        return dev
                    }
                }
            }
        }
        return nil
    }
}
