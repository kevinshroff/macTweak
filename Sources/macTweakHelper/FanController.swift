import BreezeCore
import Foundation
import os

/// Owns every SMC write. All state lives on one serial queue.
///
/// Safety rules:
/// - Manual control is leased: if the app stops renewing it (quit, crash, hang), fans go back to macOS.
/// - Targets are clamped to each fan's own minimum and maximum.
/// - If the chip gets dangerously hot while fans are manual, they are forced to full speed.
/// - Only modes this helper set are ever reset; the system's own fan states are left alone.
final class FanController: @unchecked Sendable {
    struct Fan {
        let index: Int
        let minimum: Double
        let maximum: Double
    }

    private static let manualMode = 1.0
    private static let automaticMode = 0.0

    let fans: [Fan]

    private let smc: SMC
    private let queue = DispatchQueue(label: "com.kevinshroff.Breeze.Helper.fans")
    private let log = Logger(subsystem: BreezeConstants.loggingSubsystem, category: "helper")
    private let hasTestModeKey: Bool
    private let dieTemperatureKeys: [String]

    private var requested: [Double?]
    private var manualFans: Set<Int> = []
    private var testModeEnabled = false
    private var owner: UInt64?
    private var leaseExpiry: Date?
    private var failsafeActive = false
    private var failsafeSince: Date?
    private var hotSeconds = 0
    private var lastError: String?
    private var ticks = 0
    private var timer: DispatchSourceTimer?

    init() throws {
        let smc = try SMC()
        self.smc = smc
        let count = Int(smc.number("FNum") ?? 0)
        fans = (0..<count).map { index in
            Fan(index: index,
                minimum: smc.number("F\(index)Mn") ?? 0,
                maximum: smc.number("F\(index)Mx") ?? 0)
        }
        requested = Array(repeating: nil, count: count)
        // Newer chips (M3 and later) gate manual control behind the "Ftst" key.
        hasTestModeKey = smc.exists("Ftst")
        dieTemperatureKeys = Self.discoverDieTemperatureKeys(smc)
    }

    func start() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 1, repeating: 1, leeway: .milliseconds(100))
        timer.setEventHandler { [weak self] in self?.tick() }
        timer.resume()
        self.timer = timer
        log.info("Monitoring \(self.fans.count, privacy: .public) fans, \(self.dieTemperatureKeys.count, privacy: .public) chip sensors, Ftst=\(self.hasTestModeKey, privacy: .public)")
    }

    // MARK: Requests

    /// Applies manual targets for a client and renews its lease. Returns an error description on failure.
    func setTargets(_ rpms: [Double], client: UInt64) -> String? {
        queue.sync {
            var targets: [Double?] = Array(repeating: nil, count: fans.count)
            for (index, rpm) in rpms.enumerated() where index < fans.count && rpm.isFinite && rpm >= 0 {
                targets[index] = rpm
            }
            guard targets.contains(where: { $0 != nil }) else {
                restoreLocked(reason: "all fans set to automatic")
                return nil
            }
            owner = client
            requested = targets
            leaseExpiry = Date().addingTimeInterval(BreezeConstants.leaseDuration)
            return applyLocked()
        }
    }

    /// Hands every fan back to macOS. With `force`, also resets fans left in manual mode by an earlier run.
    func restoreAutomatic(reason: String, force: Bool = false) {
        queue.sync { restoreLocked(reason: reason, force: force) }
    }

    func clientDisconnected(_ client: UInt64) {
        queue.async { [self] in
            guard owner == client else { return }
            restoreLocked(reason: "app disconnected")
        }
    }

    func statusJSON() -> String {
        queue.sync {
            let fanStates: [[String: Any]] = fans.map { fan in
                let mode: Double = smc.number("F\(fan.index)Md") ?? -1
                let target: Double = smc.number("F\(fan.index)Tg") ?? -1
                let actual: Double = smc.number("F\(fan.index)Ac") ?? -1
                let wanted: Double = requested[fan.index] ?? -1
                return [
                    "index": fan.index,
                    "min": fan.minimum,
                    "max": fan.maximum,
                    "mode": mode,
                    "target": target,
                    "actual": actual,
                    "requested": wanted,
                    "manual": manualFans.contains(fan.index),
                ]
            }
            let status: [String: Any] = [
                "build": BreezeConstants.helperBuild,
                "protocol": BreezeConstants.helperProtocolVersion,
                "fans": fanStates,
                "failsafe": failsafeActive,
                "hottest": hottestDieTemperature() ?? -1,
                "leaseRemaining": leaseExpiry.map { max(0, $0.timeIntervalSinceNow) } ?? 0,
                "hasOwner": owner != nil,
                "testModeKey": hasTestModeKey,
                "lastError": lastError ?? "",
                "chipSensors": dieTemperatureKeys.count,
                "team": CodeSigning.currentTeamIdentifier() ?? "",
            ]
            let data = (try? JSONSerialization.data(withJSONObject: status, options: [.sortedKeys])) ?? Data("{}".utf8)
            return String(decoding: data, as: UTF8.self)
        }
    }

    // MARK: Control loop

    private func tick() {
        guard !manualFans.isEmpty || requested.contains(where: { $0 != nil }) else { return }

        if let leaseExpiry, Date() > leaseExpiry {
            restoreLocked(reason: "lease expired")
            return
        }

        var needsApply = false
        if let hottest = hottestDieTemperature() {
            if !failsafeActive {
                hotSeconds = hottest >= BreezeConstants.failsafeEngageCelsius ? hotSeconds + 1 : 0
                if hotSeconds >= BreezeConstants.failsafeConfirmSeconds {
                    failsafeActive = true
                    failsafeSince = Date()
                    needsApply = true
                    log.warning("Failsafe: chip at \(hottest, privacy: .public)°C, forcing full speed")
                }
            } else if hottest <= BreezeConstants.failsafeReleaseCelsius,
                      Date().timeIntervalSince(failsafeSince ?? .distantPast) >= BreezeConstants.failsafeMinimumSeconds {
                failsafeActive = false
                failsafeSince = nil
                hotSeconds = 0
                needsApply = true
                log.info("Failsafe released at \(hottest, privacy: .public)°C")
            }
        }

        // Re-assert periodically in case the system reset a fan (for example after sleep).
        ticks += 1
        if needsApply || ticks % 3 == 0 {
            applyLocked()
        }
    }

    @discardableResult
    private func applyLocked() -> String? {
        var errors: [String] = []
        let wantsManual = requested.contains { $0 != nil }

        if wantsManual, hasTestModeKey, !testModeEnabled {
            do {
                try smc.write("Ftst", number: 1)
                testModeEnabled = true
            } catch {
                errors.append("unlock: \(error)")
            }
        }

        for fan in fans {
            let key = "F\(fan.index)"
            if let rpm = requested[fan.index] {
                let target = failsafeActive ? fan.maximum : min(max(rpm, fan.minimum), fan.maximum)
                do {
                    if smc.number("\(key)Md") != Self.manualMode {
                        try smc.write("\(key)Md", number: Self.manualMode)
                    }
                    manualFans.insert(fan.index)
                    let current = smc.number("\(key)Tg")
                    if current == nil || abs(current! - target) >= 1 {
                        try smc.write("\(key)Tg", number: target)
                    }
                } catch {
                    errors.append("fan \(fan.index): \(error)")
                }
            } else if manualFans.contains(fan.index) {
                releaseFan(fan.index, errors: &errors)
            }
        }

        if !wantsManual, testModeEnabled {
            try? smc.write("Ftst", number: 0)
            testModeEnabled = false
        }

        lastError = errors.isEmpty ? nil : errors.joined(separator: "; ")
        if let lastError {
            log.error("Apply failed: \(lastError, privacy: .public)")
        }
        return lastError
    }

    private func restoreLocked(reason: String, force: Bool = false) {
        let wasManual = !manualFans.isEmpty
        var errors: [String] = []
        for fan in fans where force || manualFans.contains(fan.index) {
            releaseFan(fan.index, errors: &errors)
        }
        if hasTestModeKey, testModeEnabled || (force && smc.number("Ftst") == 1) {
            try? smc.write("Ftst", number: 0)
        }
        testModeEnabled = false
        manualFans.removeAll()
        requested = Array(repeating: nil, count: fans.count)
        owner = nil
        leaseExpiry = nil
        failsafeActive = false
        failsafeSince = nil
        hotSeconds = 0
        lastError = errors.isEmpty ? nil : errors.joined(separator: "; ")
        if wasManual || force {
            log.info("Fans returned to macOS: \(reason, privacy: .public)")
        }
    }

    /// Returns a fan to automatic, but only if it is still in the manual mode we set.
    private func releaseFan(_ index: Int, errors: inout [String]) {
        if smc.number("F\(index)Md") == Self.manualMode {
            do {
                try smc.write("F\(index)Md", number: Self.automaticMode)
            } catch {
                errors.append("release fan \(index): \(error)")
                return
            }
        }
        manualFans.remove(index)
    }

    // MARK: Sensors

    private func hottestDieTemperature() -> Double? {
        dieTemperatureKeys.compactMap { smc.number($0) }.filter { $0 > 0 && $0 < 150 }.max()
    }

    /// CPU and GPU die sensors across M1–M4 live under these prefixes.
    private static func discoverDieTemperatureKeys(_ smc: SMC) -> [String] {
        let prefixes = ["Tp", "Te", "Tf", "Tg"]
        let keys = (try? smc.allKeys()) ?? []
        return keys.filter { key in
            guard prefixes.contains(where: key.hasPrefix),
                  let value = try? smc.read(key), value.type == "flt ",
                  let celsius = value.doubleValue
            else { return false }
            return celsius > 10 && celsius < 130
        }
    }
}
