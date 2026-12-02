import BreezeCore
import SwiftUI

struct MenuBarView: View {
    @ObservedObject var settings = SettingsStore.shared
    @ObservedObject var manager = TweakManager.shared
    @ObservedObject var lidAngle = TweakManager.shared.lidAngleTweak
    @ObservedObject var menuBarManager = TweakManager.shared.menuBarManagerTweak
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Header
            HStack {
                Text("macTweak")
                    .font(.headline)
                Spacer()
                if manager.hasAccessibilityPermission {
                    Label("Active", systemImage: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.green)
                } else {
                    Label("Needs Permission", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }

            if !manager.hasAccessibilityPermission {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Accessibility access is required for Auto-Quit, Dock Click, Mouse Tweaks, and Menu Bar Overflow.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    Button("Grant Accessibility Permission…") {
                        manager.requestAccessibilityPermission()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
                .padding(8)
                .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            }

            // Live Telemetry Strip (Breeze + Lid Angle)
            if settings.breezeEnabled || settings.lidAngleEnabled {
                HStack(spacing: 10) {
                    if settings.breezeEnabled {
                        Button {
                            openWindow(id: "breeze-dashboard")
                            NSApp.activate(ignoringOtherApps: true)
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "fanblades.fill")
                                    .foregroundStyle(manager.breezeModel.activeMode == .automatic ? Color.secondary : Color.accentColor)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(cpuTempText)
                                        .font(.caption.weight(.semibold).monospacedDigit())
                                    Text(manager.breezeModel.activeMode.rawValue.capitalized)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(7)
                            .background(.quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 8))
                        }
                        .buttonStyle(.plain)
                        .help("Open Thermal & Fan Dashboard")
                    }

                    if settings.lidAngleEnabled {
                        HStack(spacing: 6) {
                            Image(systemName: "laptopcomputer")
                                .foregroundStyle(.secondary)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(lidAngle.angleText)
                                    .font(.caption.weight(.semibold).monospacedDigit())
                                Text(settings.lidAngleSleepEnabled ? "Sleep ≤ \(settings.lidAngleSleepThreshold)°" : "Lid Angle")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(7)
                        .background(.quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }

            Divider()

            // Quick Toggles
            VStack(alignment: .leading, spacing: 7) {
                quickToggle("Auto-Quit on Last Window Close", isOn: $settings.autoQuitEnabled)
                quickToggle("Dock Click → New Window Here", isOn: $settings.dockNewWindowEnabled)
                quickToggle("Menu Bar Manager (Notch-Aware)", isOn: $settings.menuBarManagerEnabled)
                quickToggle("Mouse Tweaks (LinearMouse + Mos)", isOn: $settings.mouseTweaksEnabled)
                quickToggle("BlueSnooze (BT off on sleep)", isOn: $settings.blueSnoozeEnabled)
                quickToggle("Thermal & Fan Control (Breeze)", isOn: $settings.breezeEnabled)
                quickToggle("Lid Angle Sleep", isOn: $settings.lidAngleEnabled)
            }

            if settings.menuBarManagerEnabled {
                HStack(spacing: 8) {
                    Button {
                        menuBarManager.toggleOverflowBar()
                    } label: {
                        Label("Overflow Bar", systemImage: "menubar.rectangle")
                            .frame(maxWidth: .infinity)
                    }
                    .controlSize(.small)

                    Button {
                        menuBarManager.toggleExpanded()
                    } label: {
                        Label(menuBarManager.isExpanded ? "Collapse" : "Expand",
                              systemImage: menuBarManager.isExpanded ? "chevron.right" : "chevron.left")
                            .frame(maxWidth: .infinity)
                    }
                    .controlSize(.small)
                }
            }

            Divider()

            Toggle("Launch at Login", isOn: Binding(
                get: { settings.launchAtLogin },
                set: { settings.setLaunchAtLogin($0) }
            ))
            .toggleStyle(.switch)
            .controlSize(.small)

            Divider()

            HStack(spacing: 8) {
                Button("Dashboard") {
                    openWindow(id: "breeze-dashboard")
                    NSApp.activate(ignoringOtherApps: true)
                }
                Button("Settings & Log…") {
                    openWindow(id: "settings")
                    NSApp.activate(ignoringOtherApps: true)
                }
                Spacer()
                Button("Quit") {
                    NSApp.terminate(nil)
                }
            }
            .controlSize(.small)
        }
        .padding(12)
        .frame(width: 320)
        .onAppear {
            manager.refreshSystemStatus()
            manager.breezeModel.isUIVisible = true
        }
        .onDisappear {
            manager.breezeModel.isUIVisible = false
        }
    }

    private func quickToggle(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(title, isOn: isOn)
            .toggleStyle(.switch)
            .controlSize(.small)
            .font(.callout)
    }

    private var cpuTempText: String {
        guard let val = manager.breezeModel.snapshot.cpu else { return "—°" }
        return manager.breezeModel.settings.unit == .celsius
            ? String(format: "%.0f°C", val)
            : String(format: "%.0f°F", val * 9.0 / 5.0 + 32.0)
    }
}
