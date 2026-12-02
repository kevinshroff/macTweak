import AppKit
import Combine

@MainActor
final class TweakManager: ObservableObject {
    static let shared = TweakManager()

    let autoQuitTweak = AutoQuitTweak()
    let dockNewWindowTweak = DockNewWindowTweak()

    @Published private(set) var hasAccessibilityPermission: Bool = false
    @Published private(set) var isSpaceAutoSwitchDisabled: Bool = false

    private var permissionPollTimer: Timer?
    private var cancellables: Set<AnyCancellable> = []

    private init() {
        refreshSystemStatus()
        bindSettings()
        syncRunningState()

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
    }

    func requestAccessibilityPermission() {
        _ = AccessibilityHelper.isTrusted(prompt: true)
        AccessibilityHelper.openAccessibilitySettings()
        startPermissionPolling()
    }

    private func bindSettings() {
        let settings = SettingsStore.shared

        settings.$autoQuitEnabled
            .dropFirst()
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.syncRunningState()
                }
            }
            .store(in: &cancellables)

        settings.$dockNewWindowEnabled
            .dropFirst()
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.syncRunningState()
                }
            }
            .store(in: &cancellables)
    }

    private func syncRunningState() {
        let settings = SettingsStore.shared

        guard hasAccessibilityPermission else {
            autoQuitTweak.stop()
            dockNewWindowTweak.stop()
            return
        }

        if settings.autoQuitEnabled {
            autoQuitTweak.start()
        } else {
            autoQuitTweak.stop()
        }

        if settings.dockNewWindowEnabled {
            dockNewWindowTweak.start()
        } else {
            dockNewWindowTweak.stop()
        }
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
