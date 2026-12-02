import Foundation

public enum FanMode: String, Codable, CaseIterable, Identifiable, Sendable {
    /// macOS decides, exactly like stock.
    case automatic
    /// Stock-like behaviour that reacts earlier and harder, and also watches the palm rest.
    case boost
    /// One speed, set by you.
    case fixed
    /// Full speed.
    case max

    public var id: String { rawValue }
}

/// What the app asks the helper to do.
public enum FanCommand: Equatable, Sendable {
    case automatic
    /// Target RPM per fan.
    case manual([Double])
}

/// What currently decides the fan speed in Boost mode.
public enum BoostDriver: Equatable, Sendable {
    /// Cool enough that macOS is in charge.
    case system
    case chip
    case palmRest
}

/// The shape of Boost mode, derived from one strength value between 0 (close to stock) and 1 (maximum cooling).
public struct BoostCurve: Equatable, Sendable {
    public var strength: Double

    public init(strength: Double) {
        self.strength = min(max(strength, 0), 1)
    }

    /// Chip temperature where Boost first spins the fans up, and where they reach full speed.
    public var chipOnset: Double { lerp(66, 46, strength) }
    public var chipFull: Double { lerp(100, 80, strength) }
    /// >1 keeps the low end quieter; 1 is a straight line.
    public var exponent: Double { lerp(1.6, 1.0, strength) }

    /// Palm rest temperature where Boost starts cooling the case, and where that effort peaks.
    /// macOS lets the palm rest sit at 36–38 °C with fans at their inaudible minimum.
    public var touchOnset: Double { lerp(35, 31, strength) }
    public var touchFull: Double { touchOnset + 5 }
    /// The most of the fan range a warm palm rest alone can ask for.
    public var touchCeiling: Double { lerp(0.3, 0.75, strength) }

    /// Share of the fan range (0…1) the chip temperature asks for, or nil below the onset.
    public func chipDemand(_ celsius: Double) -> Double? {
        guard celsius >= chipOnset else { return nil }
        let x = min(max((celsius - chipOnset) / (chipFull - chipOnset), 0), 1)
        return pow(x, exponent)
    }

    /// Share of the fan range (0…1) the palm rest asks for, or nil below the onset.
    public func touchDemand(_ celsius: Double) -> Double? {
        guard celsius >= touchOnset else { return nil }
        let x = min(max((celsius - touchOnset) / (touchFull - touchOnset), 0), 1)
        return x * touchCeiling
    }

    /// Fan speed for a chip temperature, ignoring the palm rest. Nil means macOS is in charge.
    public func rpm(forChip celsius: Double, minimum: Double, maximum: Double) -> Double? {
        chipDemand(celsius).map { minimum + $0 * (maximum - minimum) }
    }
}

/// Roughly how macOS drives these fans, for comparison in the UI. Measured on a 16" M1 Max:
/// with a cool case the fans stayed off through two minutes of all-core load at 66–68 °C.
public enum StockCurveEstimate {
    public static func rpm(forChip celsius: Double, minimum: Double, maximum: Double) -> Double? {
        guard celsius >= 75 else { return nil }
        guard celsius >= 88 else { return minimum }
        let x = min((celsius - 88) / (102 - 88), 1)
        return minimum + x * 0.5 * (maximum - minimum)
    }
}

/// Turns sensor readings into fan commands. Holds the smoothing and hysteresis state,
/// so keep one instance alive and call `command(for:now:)` once per poll.
public struct FanPolicy: Sendable {
    public var mode: FanMode = .automatic {
        didSet { if mode != oldValue { reset() } }
    }
    public var boost = BoostCurve(strength: 0.5)
    public var watchPalmRest = true
    public var fixedRPM: Double = 2500

    public private(set) var driver: BoostDriver = .system
    public private(set) var smoothedChip: Double?
    public private(set) var smoothedTouch: Double?

    private var engagedSince: Date?
    private var lastTargets: [Double] = []
    private var lastPoll: Date?

    // Tuning. Boost reacts to sustained heat, not to the brief spikes of opening an app,
    // and lets go slowly so the fans don't hunt.
    static let chipRiseSeconds = 15.0
    static let chipFallSeconds = 30.0
    static let touchSeconds = 20.0
    static let chipHysteresis = 4.0
    static let touchHysteresis = 1.5
    static let minimumEngagedSeconds = 90.0
    static let rampUpPerSecond = 400.0
    static let rampDownPerSecond = 80.0
    static let deadband = 25.0

    public init() {}

    /// Forget smoothing and hysteresis state, for example after waking from sleep.
    public mutating func reset() {
        smoothedChip = nil
        smoothedTouch = nil
        engagedSince = nil
        lastTargets = []
        lastPoll = nil
        driver = .system
    }

    public mutating func command(for snapshot: ThermalSnapshot, now: Date = Date()) -> FanCommand {
        let fans = snapshot.fans
        guard !fans.isEmpty else { return .automatic }

        switch mode {
        case .automatic:
            driver = .system
            return .automatic
        case .max:
            driver = .system
            return .manual(fans.map(\.maximum))
        case .fixed:
            driver = .system
            return .manual(fans.map { min(max(fixedRPM, $0.minimum), $0.maximum) })
        case .boost:
            return boostCommand(snapshot, now: now)
        }
    }

    private mutating func boostCommand(_ snapshot: ThermalSnapshot, now: Date) -> FanCommand {
        guard let chip = snapshot.chip else {
            // Without a chip reading there's nothing safe to base a curve on.
            reset()
            return .automatic
        }
        let dt = lastPoll.map { min(max(now.timeIntervalSince($0), 0.1), 10) } ?? 1
        lastPoll = now

        if let previous = smoothedChip {
            smoothedChip = Self.smooth(previous, toward: chip, dt: dt,
                                       seconds: chip > previous ? Self.chipRiseSeconds : Self.chipFallSeconds)
        } else {
            // A first reading taken right after launch or a mode switch is often a spike (the switch
            // itself is work). Start just under the onset and let real heat rise through the smoothing.
            smoothedChip = min(chip, boost.chipOnset - 1)
        }
        if let touch = snapshot.touch, watchPalmRest {
            smoothedTouch = Self.smooth(smoothedTouch, toward: touch, dt: dt, seconds: Self.touchSeconds)
        } else {
            smoothedTouch = nil
        }

        let chipDemand = smoothedChip.flatMap(boost.chipDemand)
        let touchDemand = smoothedTouch.flatMap(boost.touchDemand)

        if chipDemand == nil, touchDemand == nil {
            // Below both onsets. Stay on at minimum briefly (hysteresis) before handing back to macOS.
            guard let engagedSince, !canDisengage(since: engagedSince, now: now) else {
                engagedSince = nil
                lastTargets = []
                driver = .system
                return .automatic
            }
        }

        if engagedSince == nil {
            engagedSince = now
        }
        let demand = max(chipDemand ?? 0, touchDemand ?? 0)
        driver = (touchDemand ?? 0) > (chipDemand ?? 0) ? .palmRest : .chip

        let desired = snapshot.fans.map { $0.minimum + demand * ($0.maximum - $0.minimum) }
        let targets = ramp(from: lastTargets, to: desired, fans: snapshot.fans, dt: dt)
        lastTargets = targets
        return .manual(targets)
    }

    private func canDisengage(since: Date, now: Date) -> Bool {
        guard now.timeIntervalSince(since) >= Self.minimumEngagedSeconds else { return false }
        let chipCool = (smoothedChip ?? 0) < boost.chipOnset - Self.chipHysteresis
        let touchCool = smoothedTouch.map { $0 < boost.touchOnset - Self.touchHysteresis } ?? true
        return chipCool && touchCool
    }

    /// Limits how fast targets move so speed changes are smooth and quiet.
    private func ramp(from previous: [Double], to desired: [Double], fans: [FanState], dt: Double) -> [Double] {
        desired.enumerated().map { index, goal in
            // With no previous target, start from wherever the fan physically is.
            let previousTarget = index < previous.count ? previous[index] : fans[index].actual
            let start = max(previousTarget, fans[index].minimum)
            let delta = goal - start
            if abs(delta) < Self.deadband { return start }
            let step = delta > 0 ? min(delta, Self.rampUpPerSecond * dt) : max(delta, -Self.rampDownPerSecond * dt)
            return start + step
        }
    }

    private static func smooth(_ current: Double?, toward value: Double, dt: Double, seconds: Double) -> Double {
        guard let current else { return value }
        let alpha = 1 - exp(-dt / seconds)
        return current + alpha * (value - current)
    }
}

func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double {
    a + (b - a) * t
}
