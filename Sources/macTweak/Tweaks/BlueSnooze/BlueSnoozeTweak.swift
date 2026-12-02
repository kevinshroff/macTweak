import AppKit
import Darwin
import Foundation

/// Disables Bluetooth when the Mac goes to sleep and re-enables it on wake (if it was on before sleep).
/// Event-driven via NSWorkspace sleep/wake notifications: 0% CPU and 0 wakeups while awake.
@MainActor
final class BlueSnoozeTweak: ObservableObject, TweakModule {
    let id = "blue-snooze"
    let name = "BlueSnooze"
    let summary = "Turns Bluetooth off when your Mac sleeps and restores it on wake."

    private(set) var isRunning = false
    @Published private(set) var isBluetoothSupported = false

    private var sleepObserver: NSObjectProtocol?
    private var wakeObserver: NSObjectProtocol?
    private var wasBluetoothEnabledBeforeSleep = false

    private typealias GetPowerStateFn = @convention(c) () -> Int32
    private typealias SetPowerStateFn = @convention(c) (Int32) -> Void

    private var handle: UnsafeMutableRawPointer?
    private var getPowerStateFn: GetPowerStateFn?
    private var setPowerStateFn: SetPowerStateFn?

    init() {
        loadBluetoothSymbols()
    }

    deinit {
        if let handle {
            dlclose(handle)
        }
    }

    private func loadBluetoothSymbols() {
        let path = "/System/Library/Frameworks/IOBluetooth.framework/IOBluetooth"
        guard let lib = dlopen(path, RTLD_LAZY) else {
            isBluetoothSupported = false
            return
        }
        handle = lib
        if let getSym = dlsym(lib, "IOBluetoothPreferenceGetControllerPowerState"),
           let setSym = dlsym(lib, "IOBluetoothPreferenceSetControllerPowerState") {
            getPowerStateFn = unsafeBitCast(getSym, to: GetPowerStateFn.self)
            setPowerStateFn = unsafeBitCast(setSym, to: SetPowerStateFn.self)
            isBluetoothSupported = true
        } else {
            isBluetoothSupported = false
        }
    }

    func currentBluetoothPowerState() -> Bool? {
        guard let fn = getPowerStateFn else { return nil }
        return fn() != 0
    }

    func start() {
        guard !isRunning else { return }
        guard isBluetoothSupported else {
            ActivityLog.shared.record(module: "BlueSnooze", "IOBluetooth controller API unavailable on this system")
            return
        }

        isRunning = true
        let nc = NSWorkspace.shared.notificationCenter

        sleepObserver = nc.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleWillSleep()
            }
        }

        wakeObserver = nc.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleDidWake()
            }
        }

        ActivityLog.shared.record(module: "BlueSnooze", "Active (listening for sleep/wake)")
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false

        let nc = NSWorkspace.shared.notificationCenter
        if let sleepObserver { nc.removeObserver(sleepObserver) }
        if let wakeObserver { nc.removeObserver(wakeObserver) }
        sleepObserver = nil
        wakeObserver = nil
        wasBluetoothEnabledBeforeSleep = false

        ActivityLog.shared.record(module: "BlueSnooze", "Stopped")
    }

    private func handleWillSleep() {
        guard isRunning, let getFn = getPowerStateFn, let setFn = setPowerStateFn else { return }
        let isCurrentlyOn = (getFn() != 0)
        wasBluetoothEnabledBeforeSleep = isCurrentlyOn
        if isCurrentlyOn {
            setFn(0)
            ActivityLog.shared.record(module: "BlueSnooze", "Turned Bluetooth OFF for sleep")
        } else {
            ActivityLog.shared.record(module: "BlueSnooze", "Bluetooth already OFF before sleep (no change)")
        }
    }

    private func handleDidWake() {
        guard isRunning, let setFn = setPowerStateFn else { return }
        guard wasBluetoothEnabledBeforeSleep else { return }
        wasBluetoothEnabledBeforeSleep = false

        guard SettingsStore.shared.blueSnoozeRestoreOnWake else {
            ActivityLog.shared.record(module: "BlueSnooze", "Wake detected (restore on wake is disabled)")
            return
        }

        // Brief delay lets the Bluetooth controller finish waking before re-enabling.
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard self.isRunning else { return }
            setFn(1)
            ActivityLog.shared.record(module: "BlueSnooze", "Restored Bluetooth ON after wake")
        }
    }
}
