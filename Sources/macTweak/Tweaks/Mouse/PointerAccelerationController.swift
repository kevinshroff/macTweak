import Darwin
import Foundation
import IOKit
import IOKit.hid

/// Known Razer DeathAdder V2 Pro USB / 2.4GHz HyperSpeed / Bluetooth IDs.
enum RazerDeathAdderV2Pro {
    static let vendorID: Int = 0x1532
    static let productIDs: Set<Int> = [0x007C, 0x007D, 0x008E]
    static let appleVendorID: Int = 0x05AC

    static func matches(vendorID: Int, productID: Int, includeAllExternalMice: Bool) -> Bool {
        if vendorID == Self.vendorID && productIDs.contains(productID) {
            return true
        }
        if includeAllExternalMice && vendorID != appleVendorID && vendorID != 0 {
            return true
        }
        return false
    }
}

/// Disables macOS pointer acceleration directly on matching mouse IOHIDServiceClients
/// (Razer DeathAdder V2 Pro over USB, 2.4GHz dongle, or Bluetooth) without touching the built-in trackpad.
/// Zero event-tap overhead on mouse movement!
final class PointerAccelerationController {
    private typealias CreateClientFn = @convention(c) (CFAllocator?) -> CFTypeRef?
    private typealias CopyServicesFn = @convention(c) (CFTypeRef) -> CFArray?
    private typealias CopyPropertyFn = @convention(c) (CFTypeRef, CFString) -> CFTypeRef?
    private typealias SetPropertyFn = @convention(c) (CFTypeRef, CFString, CFTypeRef) -> Bool

    private var iokitHandle: UnsafeMutableRawPointer?
    private var createClientFn: CreateClientFn?
    private var copyServicesFn: CopyServicesFn?
    private var copyPropertyFn: CopyPropertyFn?
    private var setPropertyFn: SetPropertyFn?

    private var hidManager: IOHIDManager?
    private var isMonitoring = false
    private var onDeviceChange: (() -> Void)?

    init() {
        loadSymbols()
    }

    deinit {
        stopMonitoring()
        if let iokitHandle {
            dlclose(iokitHandle)
        }
    }

    private func loadSymbols() {
        guard let handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY) else {
            return
        }
        iokitHandle = handle
        if let c = dlsym(handle, "IOHIDEventSystemClientCreateSimpleClient"),
           let s = dlsym(handle, "IOHIDEventSystemClientCopyServices"),
           let gp = dlsym(handle, "IOHIDServiceClientCopyProperty"),
           let sp = dlsym(handle, "IOHIDServiceClientSetProperty") {
            createClientFn = unsafeBitCast(c, to: CreateClientFn.self)
            copyServicesFn = unsafeBitCast(s, to: CopyServicesFn.self)
            copyPropertyFn = unsafeBitCast(gp, to: CopyPropertyFn.self)
            setPropertyFn = unsafeBitCast(sp, to: SetPropertyFn.self)
        }
    }

    /// Applies (or restores) linear/disabled pointer acceleration for matching devices.
    /// Returns the names of matched devices.
    @discardableResult
    func apply(disableAcceleration: Bool, includeAllExternalMice: Bool) -> [String] {
        guard let createClientFn, let copyServicesFn, let copyPropertyFn, let setPropertyFn,
              let client = createClientFn(kCFAllocatorDefault),
              let services = copyServicesFn(client) as? [AnyObject] else {
            return []
        }

        var matchedNames: [String] = []
        for service in services {
            let cfService = service as CFTypeRef
            guard let vendorNum = copyPropertyFn(cfService, kIOHIDVendorIDKey as CFString) as? NSNumber,
                  let productNum = copyPropertyFn(cfService, kIOHIDProductIDKey as CFString) as? NSNumber else {
                continue
            }

            // Confirm this service is a pointer/mouse (PrimaryUsagePage == 1 Generic Desktop, PrimaryUsage == 2 Mouse)
            let usagePage = (copyPropertyFn(cfService, "PrimaryUsagePage" as CFString) as? NSNumber)?.intValue ?? 0
            let usage = (copyPropertyFn(cfService, "PrimaryUsage" as CFString) as? NSNumber)?.intValue ?? 0
            guard usagePage == 1 && usage == 2 else { continue }

            let vid = vendorNum.intValue
            let pid = productNum.intValue
            guard RazerDeathAdderV2Pro.matches(vendorID: vid, productID: pid, includeAllExternalMice: includeAllExternalMice) else {
                continue
            }

            let productName = (copyPropertyFn(cfService, kIOHIDProductKey as CFString) as? String)
                ?? String(format: "Mouse (0x%04x:0x%04x)", vid, pid)

            if disableAcceleration {
                _ = setPropertyFn(cfService, "HIDUseLinearScalingMouseAcceleration" as CFString, kCFBooleanTrue)
                let accel = NSNumber(value: -1.0)
                _ = setPropertyFn(cfService, "HIDMouseAcceleration" as CFString, accel)
            } else {
                _ = setPropertyFn(cfService, "HIDUseLinearScalingMouseAcceleration" as CFString, kCFBooleanFalse)
                let defaultAccel = NSNumber(value: 0.6875)
                _ = setPropertyFn(cfService, "HIDMouseAcceleration" as CFString, defaultAccel)
            }

            if !matchedNames.contains(productName) {
                matchedNames.append(productName)
            }
        }
        return matchedNames
    }

    func startMonitoring(onChange: @escaping () -> Void) {
        guard !isMonitoring else { return }
        isMonitoring = true
        onDeviceChange = onChange

        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let match: [String: Any] = [
            kIOHIDDeviceUsagePageKey as String: kHIDPage_GenericDesktop,
            kIOHIDDeviceUsageKey as String: kHIDUsage_GD_Mouse
        ]
        IOHIDManagerSetDeviceMatching(manager, match as CFDictionary)

        let refcon = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { ctx, _, _, _ in
            guard let ctx else { return }
            let controller = Unmanaged<PointerAccelerationController>.fromOpaque(ctx).takeUnretainedValue()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                controller.onDeviceChange?()
            }
        }, refcon)

        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        hidManager = manager
    }

    func stopMonitoring() {
        guard isMonitoring else { return }
        isMonitoring = false
        onDeviceChange = nil
        if let manager = hidManager {
            IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
            IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
            hidManager = nil
        }
    }
}
