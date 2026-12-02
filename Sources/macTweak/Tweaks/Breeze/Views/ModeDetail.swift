import BreezeCore
import SwiftUI

/// Controls and explanation for the selected mode.
struct ModeDetail: View {
    @Environment(AppModel.self) private var model
    var compact = false

    var body: some View {
        Group {
            switch model.activeMode {
            case .automatic: AutomaticDetail(compact: compact)
            case .boost: BoostDetail(compact: compact)
            case .fixed: FixedDetail(compact: compact)
            case .max: MaxDetail(compact: compact)
            }
        }
        .transition(.opacity)
    }
}

private struct AutomaticDetail: View {
    @Environment(AppModel.self) private var model
    let compact: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !compact {
                Text("macOS is in control")
                    .font(.system(size: 14, weight: .semibold))
            }
            Text("Apple's default: the fans stay off or barely spin until the chip gets hot. Quiet, but the case can get warm.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct BoostDetail: View {
    @Environment(AppModel.self) private var model
    let compact: Bool

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: compact ? 10 : 14) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Strength")
                        .font(.system(size: compact ? 12 : 14, weight: .semibold))
                    Spacer()
                    Text(BoostLevel.name(model.settings.boostStrength))
                        .font(.system(size: compact ? 12 : 13, weight: .semibold))
                        .foregroundStyle(Palette.accent)
                        .contentTransition(.interpolate)
                }
                Slider(value: $model.settings.boostStrength, in: 0...1) {
                    Text("Strength")
                } minimumValueLabel: {
                    Image(systemName: "wind").font(.system(size: 10)).foregroundStyle(.secondary)
                } maximumValueLabel: {
                    Image(systemName: "tornado").font(.system(size: 11)).foregroundStyle(.secondary)
                }
                .labelsHidden()
                .controlSize(compact ? .small : .regular)
            }

            Toggle(isOn: $model.settings.watchPalmRest) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Keep the palm rest cool")
                        .font(.system(size: compact ? 12 : 13))
                    if !compact {
                        Text("Speeds the fans up when the palm rest passes \(Format.temperature(curve.touchOnset, model.settings.unit)), even if the chip is calm.")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(.switch)
            .controlSize(.small)

            if !compact, let fan = model.fans.first {
                BoostCurveChart(curve: curve, fan: fan, chip: model.smoothedChip,
                                currentRPM: model.requestedTargets?.first, unit: model.settings.unit)
            }

            explanation
        }
    }

    private var curve: BoostCurve {
        BoostCurve(strength: model.settings.boostStrength)
    }

    /// One plain sentence about what Boost is doing right now and why.
    private var explanation: some View {
        let unit = model.settings.unit
        let chip = Format.temperature(model.snapshot.chip, unit)
        let palm = Format.temperature(model.snapshot.touch, unit)
        let text: String
        if !model.canControlFans {
            text = "Boost starts once the fan helper is installed."
        } else if let rpm = model.requestedTargets?.max() {
            let reason = model.driver == .palmRest ? "to cool the palm rest" : "to cool the chip"
            text = "Chip \(chip), palm rest \(palm) → fans at \(Format.rpm(rpm)) rpm \(reason)."
        } else {
            text = "Chip \(chip), palm rest \(palm). Cool enough, so macOS keeps control until things warm up."
        }
        return HStack(alignment: .top, spacing: 8) {
            Image(systemName: model.requestedTargets == nil ? "moon.zzz.fill" : "wind")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(model.requestedTargets == nil ? Color.secondary : Palette.accent)
                .frame(width: 14)
                .padding(.top, 1)
            Text(text)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .monospacedDigit()
        }
    }
}

private struct FixedDetail: View {
    @Environment(AppModel.self) private var model
    let compact: Bool

    private var range: ClosedRange<Double> {
        let fans = model.fans
        let lower = ((fans.map(\.minimum).max() ?? 1500) / 100).rounded(.up) * 100
        let upper = ((fans.map(\.maximum).max() ?? 6000) / 100).rounded(.down) * 100
        return lower...max(upper, lower + 100)
    }

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: compact ? 8 : 12) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(Format.rpm(model.settings.fixedRPM))
                    .font(.system(size: compact ? 22 : 30, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: model.settings.fixedRPM))
                Text("rpm")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(Format.percent(fraction) + " of max")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Slider(value: Binding(
                get: { model.settings.fixedRPM },
                set: { model.settings.fixedRPM = ($0 / 100).rounded() * 100 }
            ), in: range)
                .labelsHidden()
                .controlSize(compact ? .small : .regular)
                .animation(nil, value: model.settings.fixedRPM)
            HStack(spacing: 6) {
                preset("Quiet", 2000)
                preset("Medium", 3000)
                preset("Fast", 4500)
                Spacer()
            }
            if !compact {
                Text("Overheat protection still applies: if the chip reaches \(Format.temperature(BreezeConstants.failsafeEngageCelsius, model.settings.unit)), the fans go to full speed until it cools down.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var fraction: Double {
        let maximum = model.fans.map(\.maximum).max() ?? 6000
        return maximum > 0 ? min(model.settings.fixedRPM / maximum, 1) : 0
    }

    private func preset(_ title: String, _ rpm: Double) -> some View {
        let selected = abs(model.settings.fixedRPM - rpm) < 50
        return Button {
            withAnimation(.smooth) { model.settings.fixedRPM = min(max(rpm, range.lowerBound), range.upperBound) }
        } label: {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Capsule().fill(selected ? Palette.accent.opacity(0.18) : Color.primary.opacity(0.06)))
                .foregroundStyle(selected ? Palette.accent : .primary)
        }
        .buttonStyle(.plain)
    }
}

private struct MaxDetail: View {
    @Environment(AppModel.self) private var model
    let compact: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !compact {
                Text("Full speed")
                    .font(.system(size: 14, weight: .semibold))
            }
            Text(description)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var description: String {
        let speeds = model.fans.map { Format.rpm($0.maximum) }
        let list = speeds.count == 2 ? "\(speeds[0]) and \(speeds[1]) rpm" : speeds.joined(separator: ", ") + " rpm"
        return "Every fan at its maximum (\(list)). Loud, but nothing cools faster. Good for long renders, games and big builds."
    }
}
