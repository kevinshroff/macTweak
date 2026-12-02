import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @ObservedObject var settings = SettingsStore.shared
    @ObservedObject var manager = TweakManager.shared
    @ObservedObject var log = ActivityLog.shared

    var body: some View {
        TabView {
            AutoQuitSettingsTab()
                .tabItem {
                    Label("Auto-Quit", systemImage: "xmark.app")
                }

            DockClickSettingsTab()
                .tabItem {
                    Label("Dock Click", systemImage: "macwindow.badge.plus")
                }

            ActivityLogTab()
                .tabItem {
                    Label("Activity Log", systemImage: "list.bullet.rectangle")
                }
        }
        .padding(16)
        .frame(width: 540, height: 420)
        .onAppear {
            manager.refreshSystemStatus()
        }
    }
}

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

    private func appDisplayName(for bundleID: String) -> String {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID),
           let bundle = Bundle(url: url),
           let name = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String) {
            return name
        }
        return bundleID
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
                    description: Text("Auto-quits and Dock-click actions will appear here.")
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
