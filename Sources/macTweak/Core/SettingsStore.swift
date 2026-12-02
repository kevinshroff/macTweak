import Foundation
import ServiceManagement

@MainActor
final class SettingsStore: ObservableObject {
    static let shared = SettingsStore()

    private let defaults = UserDefaults.standard

    private enum Keys {
        static let autoQuitEnabled = "autoQuitEnabled"
        static let autoQuitExcludedBundleIDs = "autoQuitExcludedBundleIDs"
        static let autoQuitProtectOtherSpaces = "autoQuitProtectOtherSpaces"
        static let dockNewWindowEnabled = "dockNewWindowEnabled"
        static let dockNewWindowExcludedBundleIDs = "dockNewWindowExcludedBundleIDs"
    }

    /// Default apps excluded from auto-quit (Finder and common single-window / background-audio apps can be edited anytime).
    static let defaultAutoQuitExclusions: [String] = [
        "com.apple.finder"
    ]

    /// Default apps excluded from opening a new window on Dock click (typically single-window system apps).
    static let defaultDockNewWindowExclusions: [String] = [
        "com.apple.systempreferences",
        "com.apple.SystemPreferences",
        "com.apple.ActivityMonitor"
    ]

    @Published var autoQuitEnabled: Bool {
        didSet { defaults.set(autoQuitEnabled, forKey: Keys.autoQuitEnabled) }
    }

    @Published var autoQuitProtectOtherSpaces: Bool {
        didSet { defaults.set(autoQuitProtectOtherSpaces, forKey: Keys.autoQuitProtectOtherSpaces) }
    }

    @Published var autoQuitExcludedBundleIDs: [String] {
        didSet { defaults.set(autoQuitExcludedBundleIDs, forKey: Keys.autoQuitExcludedBundleIDs) }
    }

    @Published var dockNewWindowEnabled: Bool {
        didSet { defaults.set(dockNewWindowEnabled, forKey: Keys.dockNewWindowEnabled) }
    }

    @Published var dockNewWindowExcludedBundleIDs: [String] {
        didSet { defaults.set(dockNewWindowExcludedBundleIDs, forKey: Keys.dockNewWindowExcludedBundleIDs) }
    }

    @Published var launchAtLogin: Bool = false

    private init() {
        if defaults.object(forKey: Keys.autoQuitEnabled) == nil {
            self.autoQuitEnabled = true
        } else {
            self.autoQuitEnabled = defaults.bool(forKey: Keys.autoQuitEnabled)
        }

        if defaults.object(forKey: Keys.autoQuitProtectOtherSpaces) == nil {
            self.autoQuitProtectOtherSpaces = true
        } else {
            self.autoQuitProtectOtherSpaces = defaults.bool(forKey: Keys.autoQuitProtectOtherSpaces)
        }

        if let saved = defaults.stringArray(forKey: Keys.autoQuitExcludedBundleIDs) {
            self.autoQuitExcludedBundleIDs = saved
        } else {
            self.autoQuitExcludedBundleIDs = Self.defaultAutoQuitExclusions
        }

        if defaults.object(forKey: Keys.dockNewWindowEnabled) == nil {
            self.dockNewWindowEnabled = true
        } else {
            self.dockNewWindowEnabled = defaults.bool(forKey: Keys.dockNewWindowEnabled)
        }

        if let saved = defaults.stringArray(forKey: Keys.dockNewWindowExcludedBundleIDs) {
            self.dockNewWindowExcludedBundleIDs = saved
        } else {
            self.dockNewWindowExcludedBundleIDs = Self.defaultDockNewWindowExclusions
        }

        self.launchAtLogin = (SMAppService.mainApp.status == .enabled)
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
        } catch {
            ActivityLog.shared.record(module: "System", "Launch at login update failed: \(error.localizedDescription)")
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
        }
    }

    func addAutoQuitExclusion(_ bundleID: String) {
        guard !autoQuitExcludedBundleIDs.contains(bundleID) else { return }
        autoQuitExcludedBundleIDs.append(bundleID)
        autoQuitExcludedBundleIDs.sort()
    }

    func removeAutoQuitExclusion(_ bundleID: String) {
        autoQuitExcludedBundleIDs.removeAll { $0 == bundleID }
    }

    func addDockNewWindowExclusion(_ bundleID: String) {
        guard !dockNewWindowExcludedBundleIDs.contains(bundleID) else { return }
        dockNewWindowExcludedBundleIDs.append(bundleID)
        dockNewWindowExcludedBundleIDs.sort()
    }

    func removeDockNewWindowExclusion(_ bundleID: String) {
        dockNewWindowExcludedBundleIDs.removeAll { $0 == bundleID }
    }

    /// Reads the macOS Mission Control setting:
    /// "When switching to an application, switch to a Space with open windows for the application".
    /// Returns `true` when auto-switching is DISABLED (recommended for the Dock New Window tweak).
    nonisolated static func isSpaceAutoSwitchDisabled() -> Bool {
        if let value = CFPreferencesCopyAppValue("AppleSpacesSwitchOnActivate" as CFString, kCFPreferencesAnyApplication) {
            if let boolVal = value as? Bool {
                return !boolVal
            }
            if let numVal = value as? NSNumber {
                return numVal.intValue == 0
            }
        }
        return false
    }
}
