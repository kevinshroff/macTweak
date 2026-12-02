import BreezeCore
import SwiftUI
import UniformTypeIdentifiers

enum SettingsSection: String, CaseIterable, Identifiable {
    case autoQuit = "Auto-Quit"
    case dockClick = "Dock Click"
    case menuBar = "Menu Bar"
    case mouse = "Mouse Tweaks"
    case breeze = "Fans & Thermals"
    case lidAngle = "Lid Angle"
    case blueSnooze = "BlueSnooze"
    case batteryGuard = "Battery Guard"
    case animations = "Animations"
    case activityLog = "Activity Log"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .autoQuit: return "xmark.app"
        case .dockClick: return "macwindow.badge.plus"
        case .menuBar: return "menubar.rectangle"
        case .mouse: return "computermouse"
        case .breeze: return "fanblades"
        case .lidAngle: return "laptopcomputer"
        case .blueSnooze: return "moon.zzz"
        case .batteryGuard: return "battery.100percent.bolt"
        case .animations: return "hare"
        case .activityLog: return "list.bullet.rectangle"
        }
    }
}

struct SettingsView: View {
    @State private var selectedSection: SettingsSection = .autoQuit
    @ObservedObject var manager = TweakManager.shared
    var openDashboard: () -> Void = {}

    var body: some View {
        HStack(spacing: 0) {
            // Fixed sidebar avoids macOS NavigationSplitView frame-explosion/blank-pane bugs.
            VStack(alignment: .leading, spacing: 2) {
                ForEach(SettingsSection.allCases) { section in
                    Button {
                        selectedSection = section
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: section.icon)
                                .frame(width: 18)
                            Text(section.rawValue)
                                .font(.body)
                            Spacer()
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(
                            selectedSection == section
                                ? Color.accentColor.opacity(0.18)
                                : Color.clear,
                            in: RoundedRectangle(cornerRadius: 7)
                        )
                        .foregroundStyle(selectedSection == section ? Color.accentColor : Color.primary)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
            }
            .padding(10)
            .frame(width: 195)
            .background(.quaternary.opacity(0.35))

            Divider()

            Group {
                switch selectedSection {
                case .autoQuit: AutoQuitSettingsTab()
                case .dockClick: DockClickSettingsTab()
                case .menuBar: MenuBarSettingsTab()
                case .mouse: MouseSettingsTab()
                case .breeze: BreezeModuleSettingsTab(openDashboard: openDashboard)
                case .lidAngle: LidAngleSettingsTab()
                case .blueSnooze: BlueSnoozeSettingsTab()
                case .batteryGuard: BatteryGuardSettingsTab()
                case .animations: AnimationsSettingsTab()
                case .activityLog: ActivityLogTab()
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(minWidth: 740, minHeight: 520)
        .onAppear {
            manager.refreshSystemStatus()
        }
    }
}

// MARK: - Auto-Quit

private struct AutoQuitSettingsTab: View {
    @ObservedObject var settings = SettingsStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Toggle("Enable Auto-Quit on Last Window Close", isOn: $settings.autoQuitEnabled)
                .font(.headline)

            Toggle("Keep app running if it still has a window on another Space or minimized", isOn: $settings.autoQuitProtectOtherSpaces)
                .disabled(!settings.autoQuitEnabled)

            Divider()

            Text("Excluded Apps (never auto-quit)")
                .font(.subheadline.weight(.semibold))

            ExclusionListView(
                bundleIDs: settings.autoQuitExcludedBundleIDs,
                onAdd: { settings.addAutoQuitExclusion($0) },
                onRemove: { settings.removeAutoQuitExclusion($0) }
            )
        }
    }
}

// MARK: - Dock Click

private struct DockClickSettingsTab: View {
    @ObservedObject var settings = SettingsStore.shared
    @ObservedObject var manager = TweakManager.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Toggle("Enable Dock Click → New Window in Current Space", isOn: $settings.dockNewWindowEnabled)
                .font(.headline)

            HStack(spacing: 8) {
                Image(systemName: manager.isSpaceAutoSwitchDisabled ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(manager.isSpaceAutoSwitchDisabled ? .green : .orange)
                Text(manager.isSpaceAutoSwitchDisabled
                     ? "macOS auto-switch Spaces on app activate is OFF (recommended)."
                     : "macOS auto-switch Spaces on app activate is currently ON.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Refresh") {
                    manager.refreshSystemStatus()
                }
                .controlSize(.small)
            }
            .padding(8)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))

            Divider()

            Text("Excluded Apps (don't auto-open new window)")
                .font(.subheadline.weight(.semibold))

            ExclusionListView(
                bundleIDs: settings.dockNewWindowExcludedBundleIDs,
                onAdd: { settings.addDockNewWindowExclusion($0) },
                onRemove: { settings.removeDockNewWindowExclusion($0) }
            )
        }
    }
}

// MARK: - Menu Bar Manager (Better Hidden Bar)

private struct MenuBarSettingsTab: View {
    @ObservedObject var settings = SettingsStore.shared
    @ObservedObject var manager = TweakManager.shared
    @ObservedObject var menuBar = TweakManager.shared.menuBarManagerTweak

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Toggle("Enable Menu Bar Manager (Notch-Aware)", isOn: $settings.menuBarManagerEnabled)
                .font(.headline)

            let conflicts = manager.runningConflictingApps(for: ["Hidden Bar", "com.dwarvesv.minimalbar", "Bartender", "Ice"])
            if !conflicts.isEmpty {
                ConflictBanner(apps: conflicts, hint: "Quit standalone menu bar managers before enabling to avoid duplicate dividers.")
            }

            Text("Command-drag menu bar icons to the left of the `|` divider to hide them. Click the `‹` arrow to expand/collapse, or right-click to open the horizontally scrollable overflow bar that reveals icons clipped behind the notch.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Divider()

            Toggle("Show scrollable Notch Overflow Bar automatically when expanding", isOn: $settings.menuBarShowOverflowOnExpand)
                .disabled(!settings.menuBarManagerEnabled)

            Picker("Auto-collapse after expanding:", selection: $settings.menuBarAutoCollapseSeconds) {
                Text("Never").tag(0)
                Text("5 seconds").tag(5)
                Text("10 seconds").tag(10)
                Text("15 seconds").tag(15)
                Text("30 seconds").tag(30)
            }
            .pickerStyle(.menu)
            .disabled(!settings.menuBarManagerEnabled)

            HStack(spacing: 10) {
                Button("Open Scrollable Overflow Bar Now") {
                    menuBar.showOverflowBar()
                }
                .disabled(!settings.menuBarManagerEnabled)

                Button("Reset '|' Divider Next to Toggle") {
                    menuBar.resetDividerAdjacentToToggle()
                }
                .disabled(!settings.menuBarManagerEnabled)
                Spacer()
            }

            Spacer()
        }
    }
}

// MARK: - Mouse Tweaks (LinearMouse + Mos Subset)

private struct MouseSettingsTab: View {
    @ObservedObject var settings = SettingsStore.shared
    @ObservedObject var manager = TweakManager.shared
    @ObservedObject var mouse = TweakManager.shared.mouseTweaks

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Toggle("Enable Mouse Tweaks (LinearMouse + Mos)", isOn: $settings.mouseTweaksEnabled)
                    .font(.headline)

                let conflicts = manager.runningConflictingApps(for: ["LinearMouse", "com.lujjjh.LinearMouse", "com.caldis.Mos", "Mos"])
                if !conflicts.isEmpty {
                    ConflictBanner(apps: conflicts, hint: "Quit LinearMouse / Mos before enabling so scrolling isn't double-reversed or double-smoothed.")
                }

                // Device status
                HStack(spacing: 8) {
                    Image(systemName: mouse.connectedMatchedMice.isEmpty ? "computermouse" : "checkmark.circle.fill")
                        .foregroundStyle(mouse.connectedMatchedMice.isEmpty ? Color.secondary : Color.green)
                    Text(mouse.connectedMatchedMice.isEmpty
                         ? "Waiting for Razer DeathAdder V2 Pro (USB / 2.4GHz / Bluetooth). Built-in Trackpad is never modified."
                         : "Matched pointer device: \(mouse.connectedMatchedMice.joined(separator: ", "))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(8)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))

                GroupBox("Pointer (LinearMouse)") {
                    VStack(alignment: .leading, spacing: 8) {
                        Toggle("Disable pointer acceleration (linear 1:1 tracking via IOKit, 0% CPU)", isOn: $settings.mouseDisableAcceleration)
                        Toggle("Apply pointer setting to all external mice (not just Razer DeathAdder V2 Pro)", isOn: $settings.mouseApplyToAllExternalMice)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(4)
                }
                .disabled(!settings.mouseTweaksEnabled)

                GroupBox("Scrolling (LinearMouse + Mos)") {
                    VStack(alignment: .leading, spacing: 10) {
                        Toggle("Reverse vertical scroll (external mouse wheel only)", isOn: $settings.mouseReverseScroll)
                        Toggle("Shift + vertical scroll → horizontal scroll", isOn: $settings.mouseShiftHorizontalScroll)
                        Toggle("Smooth scrolling (on-demand 120Hz interpolation, sleeps when idle)", isOn: $settings.mouseSmoothScrollEnabled)
                        Toggle("Option (⌥) key for precision slow scroll", isOn: $settings.mousePrecisionModifierEnabled)
                            .disabled(!settings.mouseSmoothScrollEnabled)

                        if settings.mouseSmoothScrollEnabled {
                            sliderRow("Step", value: $settings.mouseSmoothStep, range: 10...80, step: 1, format: "%.0f px")
                            sliderRow("Speed", value: $settings.mouseSmoothSpeed, range: 1...6, step: 0.25, format: "%.2fx")
                            sliderRow("Duration", value: $settings.mouseSmoothDuration, range: 1.0...5.0, step: 0.1, format: "%.1f")
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(4)
                }
                .disabled(!settings.mouseTweaksEnabled)

                GroupBox("Per-App Scroll Overrides (e.g. FL Studio)") {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach($settings.mouseAppOverrides) { $override in
                            HStack {
                                AppIconView(bundleID: override.bundleID)
                                Text(appDisplayName(for: override.bundleID))
                                    .font(.callout)
                                Spacer()
                                Toggle("Reverse", isOn: $override.reverseVertical)
                                    .toggleStyle(.checkbox)
                                Toggle("Smooth", isOn: $override.smoothScroll)
                                    .toggleStyle(.checkbox)
                                Button(role: .destructive) {
                                    settings.removeMouseAppOverride(override.bundleID)
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.borderless)
                            }
                        }

                        HStack {
                            Menu("+ Add Running App") {
                                let runningApps = NSWorkspace.shared.runningApplications
                                    .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != nil }
                                    .sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }
                                ForEach(runningApps, id: \.processIdentifier) { app in
                                    if let bid = app.bundleIdentifier,
                                       !settings.mouseAppOverrides.contains(where: { $0.bundleID == bid }) {
                                        Button(app.localizedName ?? bid) {
                                            settings.addMouseAppOverride(bid)
                                        }
                                    }
                                }
                            }
                            Spacer()
                        }
                    }
                    .padding(4)
                }
                .disabled(!settings.mouseTweaksEnabled)
            }
        }
    }

    private func sliderRow(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double, format: String) -> some View {
        HStack {
            Text(title)
                .frame(width: 68, alignment: .leading)
                .font(.caption)
            Slider(value: value, in: range, step: step)
            Text(String(format: format, value.wrappedValue))
                .font(.caption.monospacedDigit())
                .frame(width: 52, alignment: .trailing)
        }
    }
}

// MARK: - Breeze (Fans & Thermals)

private struct BreezeModuleSettingsTab: View {
    @ObservedObject var settings = SettingsStore.shared
    @ObservedObject var manager = TweakManager.shared
    var openDashboard: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Toggle("Enable Thermal & Fan Control (Breeze)", isOn: $settings.breezeEnabled)
                    .font(.headline)
                Spacer()
                Button("Open Full Dashboard…") {
                    openDashboard()
                }
                .disabled(!settings.breezeEnabled)
            }

            let conflicts = manager.runningConflictingApps(for: ["com.kevinshroff.Breeze"])
            if !conflicts.isEmpty {
                ConflictBanner(apps: conflicts, hint: "Standalone Breeze is running. Quit it before using macTweak's fan control so both helpers don't compete.")
            }

            Toggle("Show temperature in macTweak menu bar item", isOn: $settings.showTempInMenuBar)
                .disabled(!settings.breezeEnabled)

            Divider()

            if settings.breezeEnabled {
                BreezeSettingsView()
                    .environment(manager.breezeModel)
            } else {
                Text("Enable Thermal & Fan Control above to configure Boost curves, battery/AC modes, and the privileged fan helper.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            }
        }
    }
}

// MARK: - Lid Angle

private struct LidAngleSettingsTab: View {
    @ObservedObject var settings = SettingsStore.shared
    @ObservedObject var manager = TweakManager.shared
    @ObservedObject var lid = TweakManager.shared.lidAngleTweak

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Toggle("Enable Lid Angle Sensor", isOn: $settings.lidAngleEnabled)
                .font(.headline)

            let conflicts = manager.runningConflictingApps(for: ["LidAngle"])
            if !conflicts.isEmpty {
                ConflictBanner(apps: conflicts, hint: "Standalone LidAngle is running — you can quit it now that macTweak handles lid angle sleep.")
            }

            HStack(spacing: 10) {
                Image(systemName: "laptopcomputer")
                    .font(.title2)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Current Lid Angle: \(lid.angleText)")
                        .font(.headline.monospacedDigit())
                    Text(lid.isSensorAvailable
                         ? "Polling every 5s (coalesced, paused during sleep, checked immediately on wake)."
                         : "No lid angle sensor detected on this Mac.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(10)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))

            Toggle("Show lid angle in macTweak menu bar item", isOn: $settings.showLidAngleInMenuBar)
                .disabled(!settings.lidAngleEnabled)

            Divider()

            Toggle("Put Mac to sleep when lid angle is at or below threshold", isOn: $settings.lidAngleSleepEnabled)
                .disabled(!settings.lidAngleEnabled)

            HStack {
                Text("Sleep Threshold")
                Slider(
                    value: Binding(
                        get: { Double(settings.lidAngleSleepThreshold) },
                        set: { settings.lidAngleSleepThreshold = Int($0.rounded()) }
                    ),
                    in: 5...200,
                    step: 5
                )
                Text("\(settings.lidAngleSleepThreshold)°")
                    .font(.body.monospacedDigit())
                    .frame(width: 44, alignment: .trailing)
            }
            .disabled(!settings.lidAngleEnabled || !settings.lidAngleSleepEnabled)

            Spacer()
        }
    }
}

// MARK: - BlueSnooze

private struct BlueSnoozeSettingsTab: View {
    @ObservedObject var settings = SettingsStore.shared
    @ObservedObject var manager = TweakManager.shared
    @ObservedObject var blueSnooze = TweakManager.shared.blueSnoozeTweak

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Toggle("Enable BlueSnooze", isOn: $settings.blueSnoozeEnabled)
                .font(.headline)

            let conflicts = manager.runningConflictingApps(for: ["BlueSnooze", "com.oliverpeate.BlueSnooze"])
            if !conflicts.isEmpty {
                ConflictBanner(apps: conflicts, hint: "Standalone BlueSnooze is running — you can quit it now that macTweak handles Bluetooth on sleep.")
            }

            HStack(spacing: 8) {
                let btOn = blueSnooze.currentBluetoothPowerState()
                Image(systemName: btOn == true ? "antenna.radiowaves.left.and.right" : "bolt.slash")
                    .foregroundStyle(btOn == true ? Color.blue : Color.secondary)
                Text(btOn == nil
                     ? "Bluetooth controller status unavailable"
                     : "Bluetooth is currently \(btOn! ? "ON" : "OFF") — 0% CPU while awake.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(8)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))

            Toggle("Restore Bluetooth on wake (only if it was ON before sleep)", isOn: $settings.blueSnoozeRestoreOnWake)
                .disabled(!settings.blueSnoozeEnabled)

            Spacer()
        }
    }
}

// MARK: - Battery Guard (Ventura Mode on Battery)

private struct BatteryGuardSettingsTab: View {
    @ObservedObject var settings = SettingsStore.shared
    @ObservedObject var guardTweak = TweakManager.shared.batteryGuardTweak

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Toggle("Enable Battery Guard (Ventura Mode on Battery)", isOn: $settings.batteryGuardEnabled)
                .font(.headline)

            HStack(spacing: 8) {
                Image(systemName: guardTweak.isOnBattery ? "battery.75percent" : "powerplug.fill")
                    .foregroundStyle(guardTweak.isOnBattery ? Color.green : Color.secondary)
                Text(guardTweak.isOnBattery
                     ? "On Battery — guarding \(guardTweak.activeGuardedCount) Sequoia background daemons."
                     : "On AC Power — standing by (all daemons run at full speed; 0 polling).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(8)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))

            GroupBox("On Battery Behavior") {
                VStack(alignment: .leading, spacing: 10) {
                    Label("E-core & background I/O throttling (always active on battery)", systemImage: "checkmark.circle.fill")
                        .font(.callout)
                        .foregroundStyle(.primary)
                    Text("Pins Sequoia background ML, indexing, and speech daemons to the 2 efficiency cores with throttled I/O while on battery. Full speed resumes automatically on AC.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    Divider()

                    Toggle("Also pause mediaanalysisd & photoanalysisd on battery (Ventura parity)", isOn: $settings.batteryGuardPauseMediaAnalysis)
                        .toggleStyle(.checkbox)
                    Text("Matches Ventura's AllowBattery=0 policy: pauses new photo/media analysis while on battery (existing Spotlight image search still works) and automatically resumes on AC.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(6)
            }
            .disabled(!settings.batteryGuardEnabled)

            GroupBox("Managed Sequoia Daemons") {
                Text((BatteryGuardTweak.throttleTargets.union(BatteryGuardTweak.rootThrottleTargets)).sorted().joined(separator: ", "))
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(4)
            }

            Spacer()
        }
    }
}

// MARK: - Animations (Dock Auto-Hide + Virtual Desktop Switch)

private struct AnimationsSettingsTab: View {
    @ObservedObject var animations = AnimationSpeedManager.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Animation Speed Presets")
                .font(.headline)

            GroupBox("Dock Auto-Hide Speed") {
                VStack(alignment: .leading, spacing: 8) {
                    Picker("Preset", selection: Binding(
                        get: { animations.dockAutoHidePreset },
                        set: { animations.applyDockAutoHidePreset($0) }
                    )) {
                        ForEach(AnimationSpeedPreset.allCases) { preset in
                            Text(preset.rawValue).tag(preset)
                        }
                    }
                    .pickerStyle(.segmented)

                    Text("Default uses standard macOS timing. Fast sets `autohide-delay = 0` and `autohide-time-modifier = 0.5` and restarts the Dock.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(6)
            }

            GroupBox("Virtual Desktop (Space) & Mission Control Speed") {
                VStack(alignment: .leading, spacing: 10) {
                    Picker("Preset", selection: Binding(
                        get: { animations.spaceSwitchPreset },
                        set: { animations.applySpaceSwitchPreset($0) }
                    )) {
                        ForEach(AnimationSpeedPreset.allCases) { preset in
                            Text(preset.rawValue).tag(preset)
                        }
                    }
                    .pickerStyle(.segmented)

                    Text("Fast sets `expose-animation-duration = 0.1` and `workspaces-edge-delay = 0.1` for snappy Mission Control and Space transitions.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Divider()

                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: animations.isReduceMotionEnabled ? "checkmark.circle.fill" : "sparkles")
                            .foregroundStyle(animations.isReduceMotionEnabled ? .green : .blue)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(animations.isReduceMotionEnabled
                                 ? "Reduce Motion is ON — Space switches use a near-instant crossfade instead of the slow ~2s slide."
                                 : "Tip for instant Space switching: macOS's ~2s horizontal Space slide is hardcoded in WindowServer unless Reduce Motion is enabled (which replaces it with a ~0.15s crossfade).")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)

                            Button("Open Accessibility → Display (Reduce Motion)…") {
                                animations.openReduceMotionSettings()
                            }
                            .controlSize(.small)
                        }
                    }
                }
                .padding(6)
            }

            Spacer()
        }
        .onAppear {
            animations.refresh()
        }
    }
}

// MARK: - Shared Components

private struct ConflictBanner: View {
    let apps: [String]
    let hint: String

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text("Running alongside: \(apps.joined(separator: ", "))")
                    .font(.caption.weight(.semibold))
                Text(hint)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
        }
        .padding(8)
        .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct ExclusionListView: View {
    let bundleIDs: [String]
    let onAdd: (String) -> Void
    let onRemove: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            List {
                ForEach(bundleIDs, id: \.self) { bundleID in
                    HStack {
                        AppIconView(bundleID: bundleID)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(appDisplayName(for: bundleID))
                                .font(.body)
                            Text(bundleID)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(role: .destructive) {
                            onRemove(bundleID)
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
            .listStyle(.bordered(alternatesRowBackgrounds: true))

            HStack {
                Menu("+ Add Running App") {
                    let runningApps = NSWorkspace.shared.runningApplications
                        .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != nil }
                        .sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }

                    ForEach(runningApps, id: \.processIdentifier) { app in
                        if let bid = app.bundleIdentifier, !bundleIDs.contains(bid) {
                            Button(app.localizedName ?? bid) {
                                onAdd(bid)
                            }
                        }
                    }
                }

                Button("Choose App…") {
                    chooseAppFromDisk { bundleID in
                        onAdd(bundleID)
                    }
                }

                Spacer()
            }
        }
    }

    private func chooseAppFromDisk(completion: @escaping (String) -> Void) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")

        if panel.runModal() == .OK, let url = panel.url, let bundle = Bundle(url: url), let bid = bundle.bundleIdentifier {
            completion(bid)
        }
    }
}

private func appDisplayName(for bundleID: String) -> String {
    if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID),
       let bundle = Bundle(url: url),
       let name = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
        ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String) {
        return name
    }
    return bundleID
}

private struct AppIconView: View {
    let bundleID: String

    var body: some View {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                .resizable()
                .frame(width: 22, height: 22)
        } else {
            Image(systemName: "app")
                .frame(width: 22, height: 22)
                .foregroundStyle(.secondary)
        }
    }
}

private struct ActivityLogTab: View {
    @ObservedObject var log = ActivityLog.shared

    private static let formatter: DateFormatter = {
        let df = DateFormatter()
        df.timeStyle = .medium
        df.dateStyle = .none
        return df
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Recent Activity")
                    .font(.headline)
                Spacer()
                Button("Clear") {
                    log.clear()
                }
                .disabled(log.entries.isEmpty)
            }

            if log.entries.isEmpty {
                ContentUnavailableView(
                    "No Activity Yet",
                    systemImage: "clock",
                    description: Text("Module events, auto-quits, Dock clicks, and system actions will appear here.")
                )
            } else {
                List(log.entries) { entry in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(Self.formatter.string(from: entry.timestamp))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Text(entry.module)
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(.quaternary, in: Capsule())
                        Text(entry.message)
                            .font(.caption)
                    }
                }
                .listStyle(.bordered(alternatesRowBackgrounds: true))
            }
        }
    }
}
