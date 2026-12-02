import BreezeCore
import SwiftUI

/// The main window. Each section is its own view that reads only what it shows,
/// so the once-a-second readings refresh the cards without re-rendering the charts.
struct DashboardView: View {
    @Environment(AppModel.self) private var model
    var openSettings: () -> Void = {}

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                DashboardHeader(openSettings: openSettings)
                HelperBanner()
                if model.hasFans {
                    HStack(alignment: .top, spacing: 14) {
                        TemperatureCard()
                        FansCard()
                    }
                    .fixedSize(horizontal: false, vertical: true)

                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .firstTextBaseline) {
                            SectionLabel("Fan mode")
                            Spacer()
                            PowerSourceHint()
                        }
                        ModePicker()
                        ModeDetail()
                            .card()
                    }
                } else {
                    TemperatureCard()
                    Label("This Mac has no fans, so there's nothing to control. Breeze still shows its temperatures.",
                          systemImage: "info.circle")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .card()
                }

                VStack(alignment: .leading, spacing: 10) {
                    SectionLabel("Last 10 minutes")
                    HistorySection()
                        .card()
                }

                VStack(alignment: .leading, spacing: 10) {
                    SectionLabel("Sensors")
                    SensorsSection()
                        .card()
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 34)
            .padding(.bottom, 24)
        }
        .background(DashboardBackground())
        .frame(minWidth: 700, minHeight: 560)
    }
}

private struct DashboardHeader: View {
    @Environment(AppModel.self) private var model
    let openSettings: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            AppGlyph(size: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text("Breeze")
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            StatusPill(status: model.status)
            Button(action: openSettings) {
                Image(systemName: "gearshape")
                    .font(.system(size: 14, weight: .medium))
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .help("Settings")
        }
    }

    private var subtitle: String {
        let count = model.fans.count
        guard count > 0 else { return model.chipName }
        return "\(model.chipName) · \(count == 1 ? "1 fan" : "\(count) fans")"
    }
}

private struct TemperatureCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let snapshot = model.snapshot
        let unit = model.settings.unit
        HStack(spacing: 22) {
            TemperatureRing(celsius: snapshot.cpu, unit: unit, caption: "CPU")
                .frame(width: 128, height: 128)
            VStack(spacing: 10) {
                ReadingRow(symbol: "square.stack.3d.up.fill", title: "GPU",
                           value: Format.temperature(snapshot.gpu, unit), color: Palette.chip(snapshot.gpu))
                ReadingRow(symbol: "hand.raised.fill", title: "Palm rest",
                           value: Format.temperature(snapshot.palmRest, unit), color: Palette.touch(snapshot.palmRest))
                ReadingRow(symbol: "battery.75percent", title: "Battery",
                           value: Format.temperature(snapshot.battery, unit), color: Palette.touch(snapshot.battery))
                ReadingRow(symbol: "internaldrive", title: "SSD",
                           value: Format.temperature(snapshot.ssd, unit), color: Palette.chip(snapshot.ssd))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .card(padding: 18)
    }
}

private struct FansCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(Array(model.fans.enumerated()), id: \.element.id) { index, fan in
                FanRow(fan: fan, requested: model.requestedTargets.flatMap { index < $0.count ? $0[index] : nil })
            }
            if let error = model.helperError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(.orange)
                    .lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .card(padding: 18)
    }
}

private struct HistorySection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HistoryChart(samples: model.history.samples, unit: model.settings.unit)
    }
}

/// A soft wash at the top: calm blue normally, warming only when the chip runs hot.
private struct DashboardBackground: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let wash = Palette.wash(model.snapshot.chip)
        ZStack(alignment: .top) {
            Color(nsColor: .windowBackgroundColor)
            LinearGradient(colors: [wash.opacity(0.14), .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: 340)
                .animation(.smooth(duration: 2), value: wash)
        }
        .ignoresSafeArea()
    }
}

/// The app's mark: a breeze-gradient squircle with a wind glyph.
struct AppGlyph: View {
    var size: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
            .fill(Palette.breeze)
            .overlay(
                Image(systemName: "wind")
                    .font(.system(size: size * 0.5, weight: .semibold))
                    .foregroundStyle(.white)
            )
            .frame(width: size, height: size)
            .shadow(color: Palette.ocean.opacity(0.3), radius: size * 0.12, y: size * 0.06)
    }
}
