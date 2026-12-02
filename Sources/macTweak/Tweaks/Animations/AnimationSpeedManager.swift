import AppKit
import Foundation

enum AnimationSpeedPreset: String, CaseIterable, Identifiable {
    case `default` = "Default"
    case fast = "Fast"

    var id: String { rawValue }
}

/// Manages macOS Dock auto-hide animation speed and Virtual Desktop (Space) switch speed presets.
@MainActor
final class AnimationSpeedManager: ObservableObject {
    static let shared = AnimationSpeedManager()

    @Published private(set) var dockAutoHidePreset: AnimationSpeedPreset = .default
    @Published private(set) var spaceSwitchPreset: AnimationSpeedPreset = .default
    @Published private(set) var isReduceMotionEnabled: Bool = false

    private init() {
        refresh()
    }

    func refresh() {
        dockAutoHidePreset = readCurrentDockPreset()
        spaceSwitchPreset = readCurrentSpacePreset()
        isReduceMotionEnabled = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    // MARK: - Dock Auto-Hide Speed

    func applyDockAutoHidePreset(_ preset: AnimationSpeedPreset) {
        switch preset {
        case .default:
            runDefaults(["delete", "com.apple.dock", "autohide-delay"])
            runDefaults(["delete", "com.apple.dock", "autohide-time-modifier"])
            ActivityLog.shared.record(module: "Animations", "Dock auto-hide speed set to Default")
        case .fast:
            runDefaults(["write", "com.apple.dock", "autohide-delay", "-float", "0"])
            runDefaults(["write", "com.apple.dock", "autohide-time-modifier", "-float", "0.5"])
            ActivityLog.shared.record(module: "Animations", "Dock auto-hide speed set to Fast (delay=0, modifier=0.5)")
        }
        restartDock()
        dockAutoHidePreset = preset
    }

    // MARK: - Virtual Desktop (Space) Switch Speed

    func applySpaceSwitchPreset(_ preset: AnimationSpeedPreset) {
        switch preset {
        case .default:
            runDefaults(["delete", "com.apple.dock", "expose-animation-duration"])
            runDefaults(["delete", "com.apple.dock", "workspaces-edge-delay"])
            ActivityLog.shared.record(module: "Animations", "Space/Mission Control animation speed set to Default")
        case .fast:
            runDefaults(["write", "com.apple.dock", "expose-animation-duration", "-float", "0.1"])
            runDefaults(["write", "com.apple.dock", "workspaces-edge-delay", "-float", "0.1"])
            ActivityLog.shared.record(module: "Animations", "Space/Mission Control animation speed set to Fast (0.1s)")
        }
        restartDock()
        spaceSwitchPreset = preset
        isReduceMotionEnabled = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    func openReduceMotionSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.universalaccess?Seeing_Display") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Helpers

    private func readCurrentDockPreset() -> AnimationSpeedPreset {
        let delay = CFPreferencesCopyAppValue("autohide-delay" as CFString, "com.apple.dock" as CFString) as? NSNumber
        let modifier = CFPreferencesCopyAppValue("autohide-time-modifier" as CFString, "com.apple.dock" as CFString) as? NSNumber
        if let delay, let modifier,
           abs(delay.doubleValue - 0.0) < 0.05,
           abs(modifier.doubleValue - 0.5) < 0.1 {
            return .fast
        }
        return .default
    }

    private func readCurrentSpacePreset() -> AnimationSpeedPreset {
        let duration = CFPreferencesCopyAppValue("expose-animation-duration" as CFString, "com.apple.dock" as CFString) as? NSNumber
        if let duration, duration.doubleValue <= 0.15 {
            return .fast
        }
        return .default
    }

    private func runDefaults(_ arguments: [String]) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
        proc.arguments = arguments
        proc.standardOutput = Pipe()
        proc.standardError = Pipe()
        try? proc.run()
        proc.waitUntilExit()
    }

    private func restartDock() {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        proc.arguments = ["Dock"]
        proc.standardOutput = Pipe()
        proc.standardError = Pipe()
        try? proc.run()
        proc.waitUntilExit()
    }
}
