import BreezeCore
import SwiftUI

/// What opens from the menu bar: the essentials and the mode switch.
struct PopoverView: View {
    @Environment(AppModel.self) private var model
    var openDashboard: () -> Void = {}
    var openSettings: () -> Void = {}
    var quit: () -> Void = {}

    var body: some View {
        let snapshot = model.snapshot
        let unit = model.settings.unit
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 16) {
                TemperatureRing(celsius: snapshot.cpu, unit: unit, caption: "CPU", lineWidth: 7, fontSize: 25)
                    .frame(width: 82, height: 82)
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(model.fans) { fan in
                        HStack(spacing: 7) {
                            SpinningFan(rpm: fan.actual, size: 12)
                            Text(fan.name)
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                            Spacer(minLength: 4)
                            Text(fan.isSpinning ? "\(Format.rpm(fan.actual)) rpm" : "Off")
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .contentTransition(.numericText(value: fan.actual))
                        }
                    }
                    HStack(spacing: 6) {
                        chip("GPU", snapshot.gpu, Palette.chip(snapshot.gpu))
                        chip("Palm", snapshot.touch, Palette.touch(snapshot.touch))
                    }
                    .padding(.top, 2)
                }
            }

            HStack {
                StatusPill(status: model.status)
                Spacer()
            }

            HelperBanner(compact: true)

            if model.hasFans {
                ModePicker(compact: true)
                PowerSourceHint(compact: true)
                if model.activeMode != .automatic {
                    ModeDetail(compact: true)
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.04)))
                }
            }

            Divider()

            HStack(spacing: 4) {
                Button(action: openDashboard) {
                    Label("Open Breeze", systemImage: "macwindow")
                }
                Spacer()
                Button(action: openSettings) {
                    Image(systemName: "gearshape")
                }
                .help("Settings")
                Button(action: quit) {
                    Image(systemName: "power")
                }
                .help("Quit Breeze (fans go back to macOS)")
            }
            .buttonStyle(.borderless)
            .font(.system(size: 12))
            .labelStyle(.titleAndIcon)
        }
        .padding(16)
        .frame(width: 340)
        .animation(.smooth(duration: 0.25), value: model.activeMode)
    }

    private func chip(_ title: String, _ celsius: Double?, _ color: Color) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text("\(title) \(Format.temperature(celsius, model.settings.unit))")
                .font(.system(size: 11, weight: .medium))
                .monospacedDigit()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Capsule().fill(Color.primary.opacity(0.06)))
    }
}
