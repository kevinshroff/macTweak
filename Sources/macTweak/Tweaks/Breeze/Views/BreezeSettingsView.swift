import BreezeCore
import SwiftUI

struct BreezeSettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Form {
            Section("General") {
                Toggle("Open Breeze at login", isOn: Binding(
                    get: { model.launchAtLogin },
                    set: { model.setLaunchAtLogin($0) }
                ))
                Picker("Temperature unit", selection: $model.settings.unit) {
                    ForEach(TemperatureUnit.allCases) { unit in
                        Text(unit.label).tag(unit)
                    }
                }
                .pickerStyle(.segmented)
            }

            if model.hasBattery {
                Section {
                    Picker("On battery", selection: $model.settings.batteryMode) {
                        Text("Same as plugged in").tag(FanMode?.none)
                        Divider()
                        ForEach(FanMode.allCases) { mode in
                            Text(mode.title).tag(FanMode?.some(mode))
                        }
                    }
                    if model.settings.batteryMode != nil {
                        Picker("Plugged in", selection: $model.settings.mode) {
                            ForEach(FanMode.allCases) { mode in
                                Text(mode.title).tag(mode)
                            }
                        }
                    }
                } header: {
                    Text("Power")
                } footer: {
                    Text("Breeze switches modes the moment you plug in or unplug. Choosing a mode in Breeze changes the one for the power source you're on.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            Section("Menu bar") {
                Picker("Show", selection: $model.settings.menuBarStyle) {
                    ForEach(MenuBarStyle.allCases) { style in
                        Text(style.label).tag(style)
                    }
                }
                Picker("Temperature", selection: $model.settings.menuBarSensor) {
                    ForEach(MenuBarSensor.allCases) { sensor in
                        Text(sensor.label).tag(sensor)
                    }
                }
                .disabled(model.settings.menuBarStyle == .fan || model.settings.menuBarStyle == .icon)
            }

            Section {
                LabeledContent("Status") {
                    helperStatus
                }
                HStack {
                    Button(HelperInstaller.isInstalled ? "Reinstall Helper…" : "Install Helper…") {
                        model.installHelper()
                    }
                    if HelperInstaller.isInstalled {
                        Button("Remove Helper…", role: .destructive) {
                            model.uninstallHelper()
                        }
                    }
                }
            } header: {
                Text("Fan helper")
            } footer: {
                Text("A small background service that changes fan speeds for Breeze. It only accepts requests from Breeze, and hands the fans back to macOS whenever Breeze quits.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Section("About") {
                LabeledContent("Version", value: Self.version)
                LabeledContent("Mac", value: model.chipName)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var helperStatus: some View {
        switch model.helperState {
        case .ready:
            Label("Running", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .checking:
            Text("Checking…").foregroundStyle(.secondary)
        case .notInstalled:
            Text("Not installed").foregroundStyle(.secondary)
        case .installing:
            Text("Installing…").foregroundStyle(.secondary)
        case .updating:
            Text("Updating…").foregroundStyle(.secondary)
        case .unreachable:
            Label("Not responding", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        case .failed:
            Label("Needs reinstalling", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        }
    }

    private static var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "dev"
        let build = info?["CFBundleVersion"] as? String ?? "0"
        return "\(short) (\(build))"
    }
}
