import AppKit
import ApplicationServices
import Foundation

/// Per-app scroll override (e.g. FL Studio disables smooth scrolling while keeping reverse scroll).
struct MouseAppOverride: Codable, Equatable, Identifiable {
    var bundleID: String
    var reverseVertical: Bool
    var smoothScroll: Bool

    var id: String { bundleID }
}

/// Unified, power-efficient replacement for the configured LinearMouse + Mos subset
/// tailored to the Razer DeathAdder V2 Pro:
/// - Disables pointer acceleration on the Razer DeathAdder V2 Pro (USB / 2.4GHz / Bluetooth) via IOKit (0% CPU)
/// - Reverses vertical mouse wheel scrolling (without affecting Trackpad)
/// - Converts Shift + vertical scroll into horizontal scroll
/// - Smooth scrolling (Mos-style step/speed/duration/precision) with an on-demand timer that sleeps when idle
@MainActor
final class MouseTweaks: ObservableObject, TweakModule {
    let id = "mouse-tweaks"
    let name = "Mouse Tweaks (LinearMouse + Mos)"
    let summary = "Disable pointer acceleration, reverse scroll, Shift→horizontal scroll, and smooth scrolling for external mice."

    private(set) var isRunning = false
    @Published private(set) var connectedMatchedMice: [String] = []

    private let accelController = PointerAccelerationController()
    private let scrollEngine = SmoothScrollEngine()
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?

    /// Magic tag placed on synthetic smooth-scroll events so our tap ignores its own output.
    private static let syntheticEventTag: Int64 = 0x4D54_574B // "MTWK"

    func start() {
        guard !isRunning else { return }
        guard AccessibilityHelper.isTrusted(prompt: false) else { return }

        isRunning = true
        applyPointerSettings()

        accelController.startMonitoring { [weak self] in
            Task { @MainActor [weak self] in
                self?.applyPointerSettings()
            }
        }

        installScrollEventTap()
        ActivityLog.shared.record(
            module: "Mouse",
            connectedMatchedMice.isEmpty
                ? "Started (watching for Razer DeathAdder V2 Pro & mouse wheel)"
                : "Started (matched: \(connectedMatchedMice.joined(separator: ", ")))"
        )
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false

        accelController.stopMonitoring()
        if SettingsStore.shared.mouseDisableAcceleration {
            accelController.apply(
                disableAcceleration: false,
                includeAllExternalMice: SettingsStore.shared.mouseApplyToAllExternalMice
            )
        }
        connectedMatchedMice = []

        scrollEngine.stop()
        removeScrollEventTap()
        ActivityLog.shared.record(module: "Mouse", "Stopped")
    }

    func applyPointerSettings() {
        guard isRunning else { return }
        let s = SettingsStore.shared
        connectedMatchedMice = accelController.apply(
            disableAcceleration: s.mouseDisableAcceleration,
            includeAllExternalMice: s.mouseApplyToAllExternalMice
        )
    }

    func syncScrollSettings() {
        let s = SettingsStore.shared
        scrollEngine.updateConfig(
            SmoothScrollConfig(
                reverseVertical: s.mouseReverseScroll,
                shiftHorizontal: s.mouseShiftHorizontalScroll,
                smoothEnabled: s.mouseSmoothScrollEnabled,
                step: s.mouseSmoothStep,
                speed: s.mouseSmoothSpeed,
                duration: s.mouseSmoothDuration,
                precisionModifierEnabled: s.mousePrecisionModifierEnabled,
                appOverrides: s.mouseAppOverrides
            )
        )
    }

    // MARK: - Event Tap (scrollWheel only — zero CPU on mouse move)

    private func installScrollEventTap() {
        syncScrollSettings()

        let mask = CGEventMask(1 << CGEventType.scrollWheel.rawValue)
        let refcon = Unmanaged.passUnretained(self).toOpaque()

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, refcon -> Unmanaged<CGEvent>? in
                guard let refcon else { return Unmanaged.passUnretained(event) }
                let tweaks = Unmanaged<MouseTweaks>.fromOpaque(refcon).takeUnretainedValue()

                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    if let existingTap = tweaks.eventTap {
                        CGEvent.tapEnable(tap: existingTap, enable: true)
                    }
                    return Unmanaged.passUnretained(event)
                }

                guard type == .scrollWheel else {
                    return Unmanaged.passUnretained(event)
                }

                // Pass through our own synthetic smooth-scroll events untouched.
                if event.getIntegerValueField(.eventSourceUserData) == MouseTweaks.syntheticEventTag {
                    return Unmanaged.passUnretained(event)
                }

                // Pass through continuous scroll events (Apple Trackpad / Magic Mouse) untouched!
                let isContinuous = event.getIntegerValueField(.scrollWheelEventIsContinuous)
                if isContinuous != 0 {
                    return Unmanaged.passUnretained(event)
                }

                return tweaks.scrollEngine.processDiscreteScrollEvent(event)
            },
            userInfo: refcon
        ) else {
            ActivityLog.shared.record(module: "Mouse", "Failed to create scroll event tap (check Accessibility permission)")
            return
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        eventTap = tap
        runLoopSource = source
    }

    private func removeScrollEventTap() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        eventTap = nil
        runLoopSource = nil
    }
}

// MARK: - Smooth Scroll Engine (Thread-Safe, On-Demand 120Hz Timer)

struct SmoothScrollConfig: Sendable {
    var reverseVertical: Bool = true
    var shiftHorizontal: Bool = true
    var smoothEnabled: Bool = true
    var step: Double = 35.0
    var speed: Double = 3.0
    var duration: Double = 3.9
    var precisionModifierEnabled: Bool = true
    var appOverrides: [MouseAppOverride] = []
}

private final class SmoothScrollEngine {
    private let lock = NSLock()
    private var config = SmoothScrollConfig()

    private var remainingY: Double = 0
    private var remainingX: Double = 0
    private var lastWheelTimestamp: CFTimeInterval = 0
    private var streakMultiplier: Double = 1.0
    private var timer: DispatchSourceTimer?
    private let queue = DispatchQueue(label: "com.kevinshroff.macTweak.smoothScroll", qos: .userInteractive)

    private static let syntheticEventTag: Int64 = 0x4D54_574B

    func updateConfig(_ newConfig: SmoothScrollConfig) {
        lock.lock()
        config = newConfig
        lock.unlock()
    }

    func stop() {
        queue.sync {
            timer?.cancel()
            timer = nil
            remainingX = 0
            remainingY = 0
        }
    }

    /// Called synchronously on the CGEventTap callback thread for discrete mouse-wheel events.
    func processDiscreteScrollEvent(_ event: CGEvent) -> Unmanaged<CGEvent>? {
        lock.lock()
        let cfg = config
        lock.unlock()

        // Resolve per-app override (e.g., FL Studio)
        let frontBundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
        let override = cfg.appOverrides.first { $0.bundleID == frontBundleID }

        let reverseVertical = override?.reverseVertical ?? cfg.reverseVertical
        let smoothEnabled = override?.smoothScroll ?? cfg.smoothEnabled

        var deltaY = event.getDoubleValueField(.scrollWheelEventPointDeltaAxis1)
        if deltaY == 0 {
            deltaY = Double(event.getIntegerValueField(.scrollWheelEventDeltaAxis1))
        }
        var deltaX = event.getDoubleValueField(.scrollWheelEventPointDeltaAxis2)
        if deltaX == 0 {
            deltaX = Double(event.getIntegerValueField(.scrollWheelEventDeltaAxis2))
        }

        if deltaY == 0 && deltaX == 0 {
            return Unmanaged.passUnretained(event)
        }

        let flags = event.flags
        let isShiftHeld = flags.contains(.maskShift)
        let isPrecisionHeld = cfg.precisionModifierEnabled && flags.contains(.maskAlternate)

        // Reverse vertical scrolling
        if reverseVertical {
            deltaY = -deltaY
        }

        // Shift + vertical scroll → horizontal scroll
        if cfg.shiftHorizontal && isShiftHeld && deltaY != 0 && deltaX == 0 {
            deltaX = deltaY
            deltaY = 0
        }

        // If smooth scrolling is OFF (either globally or via per-app override like FL Studio),
        // mutate the discrete event directly and pass it through with zero latency.
        if !smoothEnabled {
            let stepY = Int64(deltaY > 0 ? max(1, Int(deltaY.rounded())) : (deltaY < 0 ? min(-1, Int(deltaY.rounded())) : 0))
            let stepX = Int64(deltaX > 0 ? max(1, Int(deltaX.rounded())) : (deltaX < 0 ? min(-1, Int(deltaX.rounded())) : 0))
            event.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: stepY)
            event.setIntegerValueField(.scrollWheelEventDeltaAxis2, value: stepX)
            event.setDoubleValueField(.scrollWheelEventPointDeltaAxis1, value: deltaY)
            event.setDoubleValueField(.scrollWheelEventPointDeltaAxis2, value: deltaX)
            return Unmanaged.passUnretained(event)
        }

        // Smooth scrolling: enqueue pixel delta and swallow the raw discrete click.
        let signY: Double = deltaY == 0 ? 0 : (deltaY > 0 ? 1 : -1)
        let signX: Double = deltaX == 0 ? 0 : (deltaX > 0 ? 1 : -1)
        let magnitudeY = max(1.0, min(abs(deltaY), 5.0))
        let magnitudeX = max(1.0, min(abs(deltaX), 5.0))

        let now = CFAbsoluteTimeGetCurrent()
        let baseStep = isPrecisionHeld ? (cfg.step * 0.35) : cfg.step
        let maxSpeedMult = max(1.0, cfg.speed)

        queue.async { [weak self] in
            guard let self else { return }
            let dt = now - self.lastWheelTimestamp
            self.lastWheelTimestamp = now

            if dt < 0.14 {
                self.streakMultiplier = min(maxSpeedMult, self.streakMultiplier + 0.35)
            } else if dt > 0.35 {
                self.streakMultiplier = 1.0
            } else {
                self.streakMultiplier = max(1.0, self.streakMultiplier * 0.85)
            }

            let effMult = isPrecisionHeld ? 1.0 : self.streakMultiplier
            if signY != 0 {
                // If user reversed direction mid-scroll, cancel residual inertia immediately.
                if (self.remainingY > 0 && signY < 0) || (self.remainingY < 0 && signY > 0) {
                    self.remainingY = 0
                }
                self.remainingY += signY * baseStep * magnitudeY * effMult
            }
            if signX != 0 {
                if (self.remainingX > 0 && signX < 0) || (self.remainingX < 0 && signX > 0) {
                    self.remainingX = 0
                }
                self.remainingX += signX * baseStep * magnitudeX * effMult
            }

            self.ensureTimerRunning(durationFactor: cfg.duration)
        }

        return nil
    }

    private func ensureTimerRunning(durationFactor: Double) {
        if timer != nil { return }

        // 120Hz cadence matches ProMotion displays smoothly and stops completely when idle.
        let hz: Double = 120.0
        let intervalNs = UInt64((1.0 / hz) * 1_000_000_000)

        // Exponential decay factor derived from Mos's duration setting (1.0 .. 5.0).
        // Higher duration -> gentler decay -> longer smooth glide.
        let clampedDuration = max(1.0, min(6.0, durationFactor))
        let decayPerFrame = 0.28 / clampedDuration

        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now(), repeating: .nanoseconds(Int(intervalNs)), leeway: .milliseconds(1))
        t.setEventHandler { [weak self] in
            guard let self else { return }

            let stepY = self.remainingY * decayPerFrame
            let stepX = self.remainingX * decayPerFrame

            let emitY: Double
            if abs(self.remainingY) < 0.35 {
                emitY = self.remainingY
                self.remainingY = 0
            } else {
                emitY = stepY
                self.remainingY -= stepY
            }

            let emitX: Double
            if abs(self.remainingX) < 0.35 {
                emitX = self.remainingX
                self.remainingX = 0
            } else {
                emitX = stepX
                self.remainingX -= stepX
            }

            if abs(emitY) >= 0.05 || abs(emitX) >= 0.05 {
                self.postSmoothScroll(dx: emitX, dy: emitY)
            }

            if self.remainingY == 0 && self.remainingX == 0 {
                self.timer?.cancel()
                self.timer = nil
            }
        }
        timer = t
        t.resume()
    }

    private func postSmoothScroll(dx: Double, dy: Double) {
        guard let event = CGEvent(
            scrollWheelEvent2Source: nil,
            units: .pixel,
            wheelCount: 2,
            wheel1: Int32(dy.rounded()),
            wheel2: Int32(dx.rounded()),
            wheel3: 0
        ) else {
            return
        }
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        event.setDoubleValueField(.scrollWheelEventPointDeltaAxis1, value: dy)
        event.setDoubleValueField(.scrollWheelEventPointDeltaAxis2, value: dx)
        event.setIntegerValueField(.eventSourceUserData, value: Self.syntheticEventTag)
        event.post(tap: .cghidEventTap)
    }
}
