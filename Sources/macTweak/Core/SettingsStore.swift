import Foundation
import ServiceManagement

@MainActor
final class SettingsStore: ObservableObject {
    static let shared = SettingsStore()

    private let defaults = UserDefaults.standard

    private enum Keys {
        // Auto-Quit
        static let autoQuitEnabled = "autoQuitEnabled"
        static let autoQuitExcludedBundleIDs = "autoQuitExcludedBundleIDs"
        static let autoQuitProtectOtherSpaces = "autoQuitProtectOtherSpaces"

        // Dock Click New Window
        static let dockNewWindowEnabled = "dockNewWindowEnabled"
        static let dockNewWindowExcludedBundleIDs = "dockNewWindowExcludedBundleIDs"

        // Lid Angle
        static let lidAngleEnabled = "lidAngleEnabled"
        static let lidAngleSleepEnabled = "lidAngleSleepEnabled"
        static let lidAngleSleepThreshold = "lidAngleSleepThreshold"
        static let showLidAngleInMenuBar = "showLidAngleInMenuBar"

        // Breeze (Fans & Thermals)
        static let breezeEnabled = "breezeEnabled"
        static let showTempInMenuBar = "showTempInMenuBar"

        // Menu Bar Manager (Better Hidden Bar)
        static let menuBarManagerEnabled = "menuBarManagerEnabled"
        static let menuBarShowOverflowOnExpand = "menuBarShowOverflowOnExpand"
        static let menuBarAutoCollapseSeconds = "menuBarAutoCollapseSeconds"

        // Mouse Tweaks (LinearMouse + Mos subset)
        static let mouseTweaksEnabled = "mouseTweaksEnabled"
        static let mouseDisableAcceleration = "mouseDisableAcceleration"
        static let mouseApplyToAllExternalMice = "mouseApplyToAllExternalMice"
        static let mouseReverseScroll = "mouseReverseScroll"
        static let mouseShiftHorizontalScroll = "mouseShiftHorizontalScroll"
        static let mouseSmoothScrollEnabled = "mouseSmoothScrollEnabled"
        static let mouseSmoothStep = "mouseSmoothStep"
        static let mouseSmoothSpeed = "mouseSmoothSpeed"
        static let mouseSmoothDuration = "mouseSmoothDuration"
        static let mousePrecisionModifierEnabled = "mousePrecisionModifierEnabled"
        static let mouseAppOverrides = "mouseAppOverrides"

        // BlueSnooze
        static let blueSnoozeEnabled = "blueSnoozeEnabled"
        static let blueSnoozeRestoreOnWake = "blueSnoozeRestoreOnWake"

        // Battery Guard (Ventura Mode on Battery)
        static let batteryGuardEnabled = "batteryGuardEnabled"
        static let batteryGuardMode = "batteryGuardMode"
    }

    static let defaultAutoQuitExclusions: [String] = [
        "com.apple.finder"
    ]

    static let defaultDockNewWindowExclusions: [String] = [
        "com.apple.systempreferences",
        "com.apple.SystemPreferences",
        "com.apple.ActivityMonitor"
    ]

    /// Pre-configured FL Studio override matching the user's LinearMouse + Mos setup
    /// (reverse vertical scroll ON, smooth scrolling OFF so DAW knobs/timeline stay crisp).
    static let defaultMouseAppOverrides: [MouseAppOverride] = [
        MouseAppOverride(bundleID: "com.image-line.flstudio", reverseVertical: true, smoothScroll: false)
    ]

    // MARK: - Auto-Quit

    @Published var autoQuitEnabled: Bool {
        didSet { defaults.set(autoQuitEnabled, forKey: Keys.autoQuitEnabled) }
    }

    @Published var autoQuitProtectOtherSpaces: Bool {
        didSet { defaults.set(autoQuitProtectOtherSpaces, forKey: Keys.autoQuitProtectOtherSpaces) }
    }

    @Published var autoQuitExcludedBundleIDs: [String] {
        didSet { defaults.set(autoQuitExcludedBundleIDs, forKey: Keys.autoQuitExcludedBundleIDs) }
    }

    // MARK: - Dock Click New Window

    @Published var dockNewWindowEnabled: Bool {
        didSet { defaults.set(dockNewWindowEnabled, forKey: Keys.dockNewWindowEnabled) }
    }

    @Published var dockNewWindowExcludedBundleIDs: [String] {
        didSet { defaults.set(dockNewWindowExcludedBundleIDs, forKey: Keys.dockNewWindowExcludedBundleIDs) }
    }

    // MARK: - Lid Angle

    @Published var lidAngleEnabled: Bool {
        didSet { defaults.set(lidAngleEnabled, forKey: Keys.lidAngleEnabled) }
    }

    @Published var lidAngleSleepEnabled: Bool {
        didSet { defaults.set(lidAngleSleepEnabled, forKey: Keys.lidAngleSleepEnabled) }
    }

    @Published var lidAngleSleepThreshold: Int {
        didSet { defaults.set(lidAngleSleepThreshold, forKey: Keys.lidAngleSleepThreshold) }
    }

    @Published var showLidAngleInMenuBar: Bool {
        didSet { defaults.set(showLidAngleInMenuBar, forKey: Keys.showLidAngleInMenuBar) }
    }

    // MARK: - Breeze

    @Published var breezeEnabled: Bool {
        didSet { defaults.set(breezeEnabled, forKey: Keys.breezeEnabled) }
    }

    @Published var showTempInMenuBar: Bool {
        didSet { defaults.set(showTempInMenuBar, forKey: Keys.showTempInMenuBar) }
    }

    // MARK: - Menu Bar Manager

    @Published var menuBarManagerEnabled: Bool {
        didSet { defaults.set(menuBarManagerEnabled, forKey: Keys.menuBarManagerEnabled) }
    }

    @Published var menuBarShowOverflowOnExpand: Bool {
        didSet { defaults.set(menuBarShowOverflowOnExpand, forKey: Keys.menuBarShowOverflowOnExpand) }
    }

    @Published var menuBarAutoCollapseSeconds: Int {
        didSet { defaults.set(menuBarAutoCollapseSeconds, forKey: Keys.menuBarAutoCollapseSeconds) }
    }

    // MARK: - Mouse Tweaks (LinearMouse + Mos subset)

    @Published var mouseTweaksEnabled: Bool {
        didSet { defaults.set(mouseTweaksEnabled, forKey: Keys.mouseTweaksEnabled) }
    }

    @Published var mouseDisableAcceleration: Bool {
        didSet { defaults.set(mouseDisableAcceleration, forKey: Keys.mouseDisableAcceleration) }
    }

    @Published var mouseApplyToAllExternalMice: Bool {
        didSet { defaults.set(mouseApplyToAllExternalMice, forKey: Keys.mouseApplyToAllExternalMice) }
    }

    @Published var mouseReverseScroll: Bool {
        didSet { defaults.set(mouseReverseScroll, forKey: Keys.mouseReverseScroll) }
    }

    @Published var mouseShiftHorizontalScroll: Bool {
        didSet { defaults.set(mouseShiftHorizontalScroll, forKey: Keys.mouseShiftHorizontalScroll) }
    }

    @Published var mouseSmoothScrollEnabled: Bool {
        didSet { defaults.set(mouseSmoothScrollEnabled, forKey: Keys.mouseSmoothScrollEnabled) }
    }

    @Published var mouseSmoothStep: Double {
        didSet { defaults.set(mouseSmoothStep, forKey: Keys.mouseSmoothStep) }
    }

    @Published var mouseSmoothSpeed: Double {
        didSet { defaults.set(mouseSmoothSpeed, forKey: Keys.mouseSmoothSpeed) }
    }

    @Published var mouseSmoothDuration: Double {
        didSet { defaults.set(mouseSmoothDuration, forKey: Keys.mouseSmoothDuration) }
    }

    @Published var mousePrecisionModifierEnabled: Bool {
        didSet { defaults.set(mousePrecisionModifierEnabled, forKey: Keys.mousePrecisionModifierEnabled) }
    }

    @Published var mouseAppOverrides: [MouseAppOverride] {
        didSet {
            if let data = try? JSONEncoder().encode(mouseAppOverrides) {
                defaults.set(data, forKey: Keys.mouseAppOverrides)
            }
        }
    }

    // MARK: - BlueSnooze

    @Published var blueSnoozeEnabled: Bool {
        didSet { defaults.set(blueSnoozeEnabled, forKey: Keys.blueSnoozeEnabled) }
    }

    @Published var blueSnoozeRestoreOnWake: Bool {
        didSet { defaults.set(blueSnoozeRestoreOnWake, forKey: Keys.blueSnoozeRestoreOnWake) }
    }

    // MARK: - Battery Guard

    @Published var batteryGuardEnabled: Bool {
        didSet { defaults.set(batteryGuardEnabled, forKey: Keys.batteryGuardEnabled) }
    }

    @Published var batteryGuardMode: BatteryGuardMode {
        didSet { defaults.set(batteryGuardMode.rawValue, forKey: Keys.batteryGuardMode) }
    }

    // MARK: - System

    @Published var launchAtLogin: Bool = false

    private init() {
        self.autoQuitEnabled = defaults.object(forKey: Keys.autoQuitEnabled) as? Bool ?? true
        self.autoQuitProtectOtherSpaces = defaults.object(forKey: Keys.autoQuitProtectOtherSpaces) as? Bool ?? true
        self.autoQuitExcludedBundleIDs = defaults.stringArray(forKey: Keys.autoQuitExcludedBundleIDs) ?? Self.defaultAutoQuitExclusions

        self.dockNewWindowEnabled = defaults.object(forKey: Keys.dockNewWindowEnabled) as? Bool ?? true
        self.dockNewWindowExcludedBundleIDs = defaults.stringArray(forKey: Keys.dockNewWindowExcludedBundleIDs) ?? Self.defaultDockNewWindowExclusions

        self.lidAngleEnabled = defaults.object(forKey: Keys.lidAngleEnabled) as? Bool ?? true
        self.lidAngleSleepEnabled = defaults.object(forKey: Keys.lidAngleSleepEnabled) as? Bool ?? false
        let savedThreshold = defaults.integer(forKey: Keys.lidAngleSleepThreshold)
        self.lidAngleSleepThreshold = savedThreshold > 0 ? savedThreshold : 30
        self.showLidAngleInMenuBar = defaults.object(forKey: Keys.showLidAngleInMenuBar) as? Bool ?? false

        self.breezeEnabled = defaults.object(forKey: Keys.breezeEnabled) as? Bool ?? true
        self.showTempInMenuBar = defaults.object(forKey: Keys.showTempInMenuBar) as? Bool ?? true

        self.menuBarManagerEnabled = defaults.object(forKey: Keys.menuBarManagerEnabled) as? Bool ?? false
        self.menuBarShowOverflowOnExpand = defaults.object(forKey: Keys.menuBarShowOverflowOnExpand) as? Bool ?? true
        self.menuBarAutoCollapseSeconds = defaults.object(forKey: Keys.menuBarAutoCollapseSeconds) as? Int ?? 15

        // Default mouse tweaks off until user quits standalone LinearMouse/Mos to avoid double-reversing.
        self.mouseTweaksEnabled = defaults.object(forKey: Keys.mouseTweaksEnabled) as? Bool ?? false
        self.mouseDisableAcceleration = defaults.object(forKey: Keys.mouseDisableAcceleration) as? Bool ?? true
        self.mouseApplyToAllExternalMice = defaults.object(forKey: Keys.mouseApplyToAllExternalMice) as? Bool ?? false
        self.mouseReverseScroll = defaults.object(forKey: Keys.mouseReverseScroll) as? Bool ?? true
        self.mouseShiftHorizontalScroll = defaults.object(forKey: Keys.mouseShiftHorizontalScroll) as? Bool ?? true
        self.mouseSmoothScrollEnabled = defaults.object(forKey: Keys.mouseSmoothScrollEnabled) as? Bool ?? true
        self.mouseSmoothStep = defaults.object(forKey: Keys.mouseSmoothStep) as? Double ?? 35.0
        self.mouseSmoothSpeed = defaults.object(forKey: Keys.mouseSmoothSpeed) as? Double ?? 3.0
        self.mouseSmoothDuration = defaults.object(forKey: Keys.mouseSmoothDuration) as? Double ?? 3.9
        self.mousePrecisionModifierEnabled = defaults.object(forKey: Keys.mousePrecisionModifierEnabled) as? Bool ?? true
        if let data = defaults.data(forKey: Keys.mouseAppOverrides),
           let decoded = try? JSONDecoder().decode([MouseAppOverride].self, from: data) {
            self.mouseAppOverrides = decoded
        } else {
            self.mouseAppOverrides = Self.defaultMouseAppOverrides
        }

        self.blueSnoozeEnabled = defaults.object(forKey: Keys.blueSnoozeEnabled) as? Bool ?? true
        self.blueSnoozeRestoreOnWake = defaults.object(forKey: Keys.blueSnoozeRestoreOnWake) as? Bool ?? true

        self.batteryGuardEnabled = defaults.object(forKey: Keys.batteryGuardEnabled) as? Bool ?? true
        if let rawMode = defaults.string(forKey: Keys.batteryGuardMode),
           let parsed = BatteryGuardMode(rawValue: rawMode) {
            self.batteryGuardMode = parsed
        } else {
            self.batteryGuardMode = .eCoreThrottle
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

    func addMouseAppOverride(_ bundleID: String) {
        guard !mouseAppOverrides.contains(where: { $0.bundleID == bundleID }) else { return }
        mouseAppOverrides.append(MouseAppOverride(bundleID: bundleID, reverseVertical: mouseReverseScroll, smoothScroll: false))
    }

    func removeMouseAppOverride(_ bundleID: String) {
        mouseAppOverrides.removeAll { $0.bundleID == bundleID }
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
