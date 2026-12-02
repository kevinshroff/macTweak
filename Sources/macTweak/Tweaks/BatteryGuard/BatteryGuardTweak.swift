import AppKit
import Darwin
import Foundation

enum BatteryGuardMode: String, CaseIterable, Identifiable {
    case eCoreThrottle = "eCoreThrottle"
    case venturaParity = "venturaParity"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .eCoreThrottle: return "Mode A: E-Core Throttle (Zero Feature Loss)"
        case .venturaParity: return "Mode B: Ventura Parity (Pause Media/Photo Analysis on Battery)"
        }
    }

    var description: String {
        switch self {
        case .eCoreThrottle:
            return "Pins Sequoia background ML/indexing daemons to efficiency cores with throttled I/O while on battery. All features keep working; normal priority resumes immediately on AC."
        case .venturaParity:
            return "Suspends mediaanalysisd and photoanalysisd on battery (matching Ventura's AllowBattery=0) and throttles remaining Sequoia background daemons to E-cores. Automatically resumes everything on AC."
        }
    }
}

/// Restores Ventura-like battery discipline on macOS Sequoia:
/// Reacts instantly to AC ↔ Battery transitions via `PowerSourceMonitor` (zero polling on AC).
/// - Mode A: Demotes Sequoia runaway ML/indexing/speech daemons to Background QoS (`taskpolicy -b`, E-cores only) on battery.
/// - Mode B: Suspends (`SIGSTOP`) `mediaanalysisd` / `photoanalysisd` on battery and resumes (`SIGCONT`) on AC,
///   while E-core throttling the remaining daemons.
@MainActor
final class BatteryGuardTweak: ObservableObject, TweakModule {
    let id = "battery-guard"
    let name = "Battery Guard (Ventura Mode)"
    let summary = "Throttles or pauses Sequoia's battery-draining ML/indexing daemons while on battery, restoring full speed on AC."

    private(set) var isRunning = false
    @Published private(set) var isOnBattery = false
    @Published private(set) var activeGuardedCount = 0

    /// User-owned Sequoia background daemons that bypass battery limits or run at Interactive priority.
    nonisolated static let throttleTargets: Set<String> = [
        "mediaanalysisd",
        "mediaanalysisd-access",
        "photoanalysisd",
        "spotlightknowledged",
        "duetexpertd",
        "knowledgeconstructiond",
        "corespeechd"
    ]

    /// Subset suspended in Mode B (Ventura Parity) while on battery, matching Ventura's `AllowBattery = 0`.
    nonisolated static let suspendTargets: Set<String> = [
        "mediaanalysisd",
        "mediaanalysisd-access",
        "photoanalysisd"
    ]

    private let powerMonitor = PowerSourceMonitor()
    private var batteryRescanTimer: Timer?
    private var throttledPIDs: Set<pid_t> = []
    private var suspendedPIDs: Set<pid_t> = []
    private let workerQueue = DispatchQueue(label: "com.kevinshroff.macTweak.batteryGuard", qos: .utility)

    func start() {
        guard !isRunning else { return }
        isRunning = true

        powerMonitor.onChange = { [weak self] onBattery in
            self?.handlePowerSourceChange(onBattery: onBattery)
        }
        powerMonitor.start()
        isOnBattery = powerMonitor.onBattery

        applyPolicyForCurrentState()
        ActivityLog.shared.record(
            module: "Battery Guard",
            "Started (\(isOnBattery ? "On Battery — guarding active" : "On AC — standing by"))"
        )
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false

        stopRescanTimer()
        powerMonitor.onChange = nil
        restoreAllProcessesSync()
        activeGuardedCount = 0

        ActivityLog.shared.record(module: "Battery Guard", "Stopped (restored all daemon priorities)")
    }

    func applyPolicyForCurrentState() {
        guard isRunning else { return }
        if isOnBattery {
            enforceBatteryPolicy()
            startRescanTimer()
        } else {
            stopRescanTimer()
            restoreAllProcessesAsync()
        }
    }

    private func handlePowerSourceChange(onBattery: Bool) {
        guard isRunning, onBattery != isOnBattery else { return }
        isOnBattery = onBattery
        ActivityLog.shared.record(
            module: "Battery Guard",
            onBattery ? "Switched to Battery — engaging guard" : "Switched to AC — restoring full daemon speed"
        )
        applyPolicyForCurrentState()
    }

    private func startRescanTimer() {
        guard batteryRescanTimer == nil else { return }
        // Only runs on battery (60s cadence with generous 20s coalescing tolerance) to catch respawned daemons.
        let t = Timer(timeInterval: 60.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.enforceBatteryPolicy()
            }
        }
        t.tolerance = 20.0
        RunLoop.main.add(t, forMode: .common)
        batteryRescanTimer = t
    }

    private func stopRescanTimer() {
        batteryRescanTimer?.invalidate()
        batteryRescanTimer = nil
    }

    private func enforceBatteryPolicy() {
        guard isRunning, isOnBattery else { return }
        let mode = SettingsStore.shared.batteryGuardMode
        let currentThrottled = throttledPIDs
        let currentSuspended = suspendedPIDs

        workerQueue.async { [weak self] in
            let matches = Self.findMatchingUserProcesses()
            var newThrottled = currentThrottled.filter { matches[$0] != nil }
            var newSuspended = currentSuspended.filter { matches[$0] != nil }

            // If user switched from Mode B back to Mode A while on battery, resume suspended PIDs first.
            if mode == .eCoreThrottle && !newSuspended.isEmpty {
                for pid in newSuspended {
                    kill(pid, SIGCONT)
                }
                newSuspended.removeAll()
            }

            var newlyAffected: [String] = []

            for (pid, name) in matches {
                if mode == .venturaParity && Self.suspendTargets.contains(name) {
                    if !newSuspended.contains(pid) {
                        if kill(pid, SIGSTOP) == 0 {
                            newSuspended.insert(pid)
                            newlyAffected.append("\(name) (paused)")
                        }
                    }
                } else {
                    if !newThrottled.contains(pid) {
                        if Self.runTaskPolicy(background: true, pid: pid) {
                            newThrottled.insert(pid)
                            newlyAffected.append("\(name) (E-core)")
                        }
                    }
                }
            }

            let count = newThrottled.union(newSuspended).count
            Task { @MainActor [weak self] in
                guard let self, self.isRunning else { return }
                self.throttledPIDs = newThrottled
                self.suspendedPIDs = newSuspended
                self.activeGuardedCount = count
                if !newlyAffected.isEmpty {
                    ActivityLog.shared.record(
                        module: "Battery Guard",
                        "Applied on battery: \(newlyAffected.sorted().joined(separator: ", "))"
                    )
                }
            }
        }
    }

    private func restoreAllProcessesAsync() {
        let toResume = suspendedPIDs
        let toRestore = throttledPIDs
        suspendedPIDs.removeAll()
        throttledPIDs.removeAll()
        activeGuardedCount = 0

        guard !toResume.isEmpty || !toRestore.isEmpty else { return }
        workerQueue.async {
            for pid in toResume {
                kill(pid, SIGCONT)
            }
            for pid in toRestore {
                _ = Self.runTaskPolicy(background: false, pid: pid)
            }
        }
    }

    private func restoreAllProcessesSync() {
        let toResume = suspendedPIDs
        let toRestore = throttledPIDs
        suspendedPIDs.removeAll()
        throttledPIDs.removeAll()

        for pid in toResume {
            kill(pid, SIGCONT)
        }
        for pid in toRestore {
            _ = Self.runTaskPolicy(background: false, pid: pid)
        }
    }

    // MARK: - Process Discovery & taskpolicy (Zero Shell / Pure Darwin Syscalls)

    private nonisolated static func findMatchingUserProcesses() -> [pid_t: String] {
        let uid = getuid()
        let bufferCount = Int(proc_listallpids(nil, 0))
        guard bufferCount > 0 else { return [:] }

        var pids = [pid_t](repeating: 0, count: bufferCount + 64)
        let bytes = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        let count = Int(bytes) / MemoryLayout<pid_t>.size
        guard count > 0 else { return [:] }

        var result: [pid_t: String] = [:]
        var pathBuffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)

        for i in 0..<count {
            let pid = pids[i]
            guard pid > 0 else { continue }

            var bsdInfo = proc_bsdinfo()
            let infoSize = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bsdInfo, Int32(MemoryLayout<proc_bsdinfo>.size))
            guard infoSize == MemoryLayout<proc_bsdinfo>.size, bsdInfo.pbi_uid == uid else { continue }

            let pathLen = proc_pidpath(pid, &pathBuffer, UInt32(pathBuffer.count))
            guard pathLen > 0 else { continue }

            let fullPath = String(cString: pathBuffer)
            let name = (fullPath as NSString).lastPathComponent
            if throttleTargets.contains(name) {
                result[pid] = name
            }
        }
        return result
    }

    private nonisolated static func runTaskPolicy(background: Bool, pid: pid_t) -> Bool {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/sbin/taskpolicy")
        proc.arguments = [background ? "-b" : "-B", "-p", String(pid)]
        proc.standardOutput = Pipe()
        proc.standardError = Pipe()
        do {
            try proc.run()
            proc.waitUntilExit()
            return proc.terminationStatus == 0
        } catch {
            return false
        }
    }
}
