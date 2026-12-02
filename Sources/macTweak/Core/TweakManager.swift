import AppKit
import Combine

@MainActor
final class TweakManager: ObservableObject {
    static let shared = TweakManager()

    let autoQuitTweak = AutoQuitTweak()
    let dockNewWindowTweak = DockNewWindowTweak()
    let lidAngleTweak = LidAngleTweak()
    let breezeModel = AppModel()
    let menuBarManagerTweak = MenuBarManagerTweak()
    let mouseTweaks = MouseTweaks()
    let blueSnoozeTweak = BlueSnoozeTweak()
    let batteryGuardTweak = BatteryGuardTweak()

    @Published private(set) var hasAccessibilityPermission: Bool = false
    @Published private(set) var isSpaceAutoSwitchDisabled: Bool = false
    @Published private(set) var menuBarReadout: String = ""

    private var permissionPollTimer: Timer?
    private var terminateObserver: NSObjectProtocol?
    private var cancellables: Set<AnyCancellable> = []

    private init() {
        refreshSystemStatus()
        bindSettings()
        bindReadoutUpdates()
        syncRunningState()

        terminateObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.shutdownAll()
            }
        }

        if !hasAccessibilityPermission {
            startPermissionPolling()
        }
    }

    func refreshSystemStatus() {
        let trusted = AccessibilityHelper.isTrusted(prompt: false)
        if trusted != hasAccessibilityPermission {
            hasAccessibilityPermission = trusted
        }
        isSpaceAutoSwitchDisabled = SettingsStore.isSpaceAutoSwitchDisabled()
        AnimationSpeedManager.shared.refresh()
    }

    func requestAccessibilityPermission() {
        _ = AccessibilityHelper.isTrusted(prompt: true)
        AccessibilityHelper.openAccessibilitySettings()
        startPermissionPolling()
    }

    /// Detects standalone apps that would conflict with macTweak's modules if left running simultaneously.
    func runningConflictingApps(for bundleIDs: [String]) -> [String] {
        NSWorkspace.shared.runningApplications
            .filter { app in
                guard let bid = app.bundleIdentifier else { return false }
                return bundleIDs.contains { bid.localizedCaseInsensitiveContains($0) }
            }
            .compactMap { $0.localizedName }
    }

    func shutdownAll() {
        autoQuitTweak.stop()
        dockNewWindowTweak.stop()
        lidAngleTweak.stop()
        breezeModel.shutdown()
        menuBarManagerTweak.stop()
        mouseTweaks.stop()
        blueSnoozeTweak.stop()
        batteryGuardTweak.stop()
    }

    private func bindReadoutUpdates() {
        breezeModel.onUpdate = { [weak self] in
            self?.updateMenuBarReadout()
        }

        lidAngleTweak.$currentAngle
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.updateMenuBarReadout()
                }
            }
            .store(in: &cancellables)
    }

    func updateMenuBarReadout() {
        let s = SettingsStore.shared
        var parts: [String] = []
        if s.breezeEnabled, s.showTempInMenuBar, let val = breezeModel.settings.menuBarSensor.value(in: breezeModel.snapshot) {
            let formatted = breezeModel.settings.unit == .celsius
                ? String(format: "%.0f°", val)
                : String(format: "%.0f°F", val * 9.0 / 5.0 + 32.0)
            parts.append(formatted)
        }
        if s.lidAngleEnabled, s.showLidAngleInMenuBar, lidAngleTweak.currentAngle != nil {
            parts.append(lidAngleTweak.angleText)
        }
        let joined = parts.joined(separator: " ")
        if joined != menuBarReadout {
            menuBarReadout = joined
        }
    }

    private func bindSettings() {
        let s = SettingsStore.shared

        Publishers.MergeMany(
            s.$autoQuitEnabled.map { _ in () }.eraseToAnyPublisher(),
            s.$dockNewWindowEnabled.map { _ in () }.eraseToAnyPublisher(),
            s.$lidAngleEnabled.map { _ in () }.eraseToAnyPublisher(),
            s.$breezeEnabled.map { _ in () }.eraseToAnyPublisher(),
            s.$menuBarManagerEnabled.map { _ in () }.eraseToAnyPublisher(),
            s.$mouseTweaksEnabled.map { _ in () }.eraseToAnyPublisher(),
            s.$blueSnoozeEnabled.map { _ in () }.eraseToAnyPublisher(),
            s.$batteryGuardEnabled.map { _ in () }.eraseToAnyPublisher()
        )
        .dropFirst(8)
        .sink { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.syncRunningState()
                self?.updateMenuBarReadout()
            }
        }
        .store(in: &cancellables)

        s.$batteryGuardPauseMediaAnalysis
            .dropFirst()
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.batteryGuardTweak.applyPolicyForCurrentState()
                }
            }
            .store(in: &cancellables)

        Publishers.Merge(
            s.$showTempInMenuBar.map { _ in () },
            s.$showLidAngleInMenuBar.map { _ in () }
        )
        .sink { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.updateMenuBarReadout()
            }
        }
        .store(in: &cancellables)

        // Live-sync pointer & scroll settings without needing to restart MouseTweaks.
        Publishers.Merge(
            s.$mouseDisableAcceleration.map { _ in () },
            s.$mouseApplyToAllExternalMice.map { _ in () }
        )
        .dropFirst(2)
        .sink { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.mouseTweaks.applyPointerSettings()
            }
        }
        .store(in: &cancellables)

        Publishers.MergeMany(
            s.$mouseReverseScroll.map { _ in () }.eraseToAnyPublisher(),
            s.$mouseShiftHorizontalScroll.map { _ in () }.eraseToAnyPublisher(),
            s.$mouseSmoothScrollEnabled.map { _ in () }.eraseToAnyPublisher(),
            s.$mouseSmoothStep.map { _ in () }.eraseToAnyPublisher(),
            s.$mouseSmoothSpeed.map { _ in () }.eraseToAnyPublisher(),
            s.$mouseSmoothDuration.map { _ in () }.eraseToAnyPublisher(),
            s.$mousePrecisionModifierEnabled.map { _ in () }.eraseToAnyPublisher(),
            s.$mouseAppOverrides.map { _ in () }.eraseToAnyPublisher()
        )
        .dropFirst(8)
        .sink { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.mouseTweaks.syncScrollSettings()
            }
        }
        .store(in: &cancellables)
    }

    private func syncRunningState() {
        let s = SettingsStore.shared

        // Modules that do NOT require Accessibility permission:
        if s.lidAngleEnabled { lidAngleTweak.start() } else { lidAngleTweak.stop() }
        if s.breezeEnabled { breezeModel.start() } else { breezeModel.shutdown() }
        if s.blueSnoozeEnabled { blueSnoozeTweak.start() } else { blueSnoozeTweak.stop() }
        if s.batteryGuardEnabled { batteryGuardTweak.start() } else { batteryGuardTweak.stop() }
        if s.menuBarManagerEnabled { menuBarManagerTweak.start() } else { menuBarManagerTweak.stop() }

        // Modules that require Accessibility permission:
        guard hasAccessibilityPermission else {
            autoQuitTweak.stop()
            dockNewWindowTweak.stop()
            mouseTweaks.stop()
            return
        }

        if s.autoQuitEnabled { autoQuitTweak.start() } else { autoQuitTweak.stop() }
        if s.dockNewWindowEnabled { dockNewWindowTweak.start() } else { dockNewWindowTweak.stop() }
        if s.mouseTweaksEnabled { mouseTweaks.start() } else { mouseTweaks.stop() }
    }

    private func startPermissionPolling() {
        permissionPollTimer?.invalidate()
        permissionPollTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.refreshSystemStatus()
                if self.hasAccessibilityPermission {
                    self.permissionPollTimer?.invalidate()
                    self.permissionPollTimer = nil
                    ActivityLog.shared.record(module: "System", "Accessibility permission granted")
                    self.syncRunningState()
                }
            }
        }
    }
}
