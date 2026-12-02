import AppKit
import Foundation

/// Monitors the MacBook lid angle sensor and optionally puts the Mac to sleep
/// whenever the lid angle is at or below the configured threshold.
/// Power-optimized: pauses polling during system sleep, uses coalesced 5s timer tolerance,
/// and checks immediately upon wake to catch phantom wakes with a closed lid.
@MainActor
final class LidAngleTweak: ObservableObject, TweakModule {
    let id = "lid-angle"
    let name = "Lid Angle Sleep"
    let summary = "Reads the MacBook lid angle sensor and sleeps when at or below a threshold."

    private(set) var isRunning = false
    @Published private(set) var currentAngle: Double?
    @Published private(set) var isSensorAvailable = false

    private var sensor: HIDLidAngleSensor?
    private var timer: Timer?
    private var sleepObserver: NSObjectProtocol?
    private var wakeObserver: NSObjectProtocol?
    private var isSleeping = false

    private static let pollInterval: TimeInterval = 5.0

    var angleText: String {
        if let currentAngle {
            return String(format: "%.0f°", currentAngle)
        }
        return "—°"
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true

        if sensor == nil {
            let s = HIDLidAngleSensor()
            sensor = s
            isSensorAvailable = s.isAvailable
        }

        let nc = NSWorkspace.shared.notificationCenter
        sleepObserver = nc.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.isSleeping = true
                self?.stopTimer()
            }
        }

        wakeObserver = nc.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isRunning else { return }
                self.isSleeping = false
                // Immediate check on wake to catch phantom wakes while lid is still closed.
                self.tick()
                self.startTimer()
            }
        }

        tick()
        startTimer()
        ActivityLog.shared.record(
            module: "Lid Angle",
            isSensorAvailable ? "Started (current angle: \(angleText))" : "Started (no lid angle sensor detected)"
        )
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        stopTimer()

        let nc = NSWorkspace.shared.notificationCenter
        if let sleepObserver { nc.removeObserver(sleepObserver) }
        if let wakeObserver { nc.removeObserver(wakeObserver) }
        sleepObserver = nil
        wakeObserver = nil
        sensor = nil

        ActivityLog.shared.record(module: "Lid Angle", "Stopped")
    }

    private func startTimer() {
        stopTimer()
        guard isRunning, !isSleeping else { return }
        let t = Timer(timeInterval: Self.pollInterval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.tick()
            }
        }
        t.tolerance = Self.pollInterval * 0.4
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    func tick() {
        guard let value = sensor?.lidAngle() else {
            currentAngle = nil
            return
        }
        currentAngle = value

        let settings = SettingsStore.shared
        guard settings.lidAngleSleepEnabled else { return }
        let threshold = Double(max(5, settings.lidAngleSleepThreshold))
        if value <= threshold {
            ActivityLog.shared.record(
                module: "Lid Angle",
                String(format: "Lid angle %.0f° <= %.0f° — putting Mac to sleep", value, threshold)
            )
            triggerSystemSleep()
        }
    }

    private func triggerSystemSleep() {
        DispatchQueue.global(qos: .userInitiated).async {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
            process.arguments = ["sleepnow"]
            try? process.run()
            process.waitUntilExit()
        }
    }
}
