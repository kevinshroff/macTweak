import SwiftUI

struct MenuBarView: View {
    @ObservedObject var settings = SettingsStore.shared
    @ObservedObject var manager = TweakManager.shared
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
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
                    Text("Accessibility access is required to watch window closes and Dock clicks.")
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

            Divider()

            Toggle(isOn: $settings.autoQuitEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Auto-Quit on Last Window Close")
                    Text("Quits regular apps when all windows close")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .toggleStyle(.switch)

            Toggle(isOn: $settings.dockNewWindowEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Dock Click → New Window Here")
                    Text("Opens a window in this Space if none exists")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .toggleStyle(.switch)

            if settings.dockNewWindowEnabled && !manager.isSpaceAutoSwitchDisabled {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "info.circle")
                        .foregroundStyle(.blue)
                        .font(.caption)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Mission Control still auto-switches Spaces. Turn off \"Switch to a Space with open windows\" in Desktop & Dock settings.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Button("Open Desktop & Dock Settings") {
                            AccessibilityHelper.openMissionControlSettings()
                        }
                        .buttonStyle(.link)
                        .font(.caption2)
                    }
                }
                .padding(6)
                .background(.blue.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
            }

            Divider()

            Toggle("Launch at Login", isOn: Binding(
                get: { settings.launchAtLogin },
                set: { settings.setLaunchAtLogin($0) }
            ))
            .toggleStyle(.switch)

            Divider()

            HStack {
                Button("Settings & Log…") {
                    openWindow(id: "settings")
                    NSApp.activate(ignoringOtherApps: true)
                }
                Spacer()
                Button("Quit") {
                    NSApp.terminate(nil)
                }
            }
        }
        .padding(12)
        .frame(width: 300)
        .onAppear {
            manager.refreshSystemStatus()
        }
    }
}
