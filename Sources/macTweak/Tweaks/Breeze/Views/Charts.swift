import BreezeCore
import Charts
import SwiftUI

private struct CurvePoint: Identifiable {
    let celsius: Double
    let rpm: Double
    var id: Double { celsius }
}

/// Fan speed against chip temperature: Boost's curve next to roughly what macOS does.
struct BoostCurveChart: View {
    let curve: BoostCurve
    let fan: FanState
    /// The smoothed chip temperature Boost is acting on.
    let chip: Double?
    /// The speed Breeze is asking for right now, if any.
    let currentRPM: Double?
    let unit: TemperatureUnit
    var height: CGFloat = 160

    private static let domain = 35.0...100.0

    var body: some View {
        let boost = points { curve.rpm(forChip: $0, minimum: fan.minimum, maximum: fan.maximum) ?? 0 }
        let stock = points { StockCurveEstimate.rpm(forChip: $0, minimum: fan.minimum, maximum: fan.maximum) ?? 0 }

        VStack(alignment: .leading, spacing: 8) {
            Chart {
                ForEach(boost) { point in
                    AreaMark(x: .value("Chip", point.celsius), y: .value("Fan speed", point.rpm))
                        .foregroundStyle(LinearGradient(colors: [Palette.accent.opacity(0.28), Palette.accent.opacity(0.02)],
                                                        startPoint: .top, endPoint: .bottom))
                }
                ForEach(stock) { point in
                    LineMark(x: .value("Chip", point.celsius), y: .value("Fan speed", point.rpm),
                             series: .value("Curve", "macOS"))
                        .foregroundStyle(Color.secondary.opacity(0.8))
                        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                }
                ForEach(boost) { point in
                    LineMark(x: .value("Chip", point.celsius), y: .value("Fan speed", point.rpm),
                             series: .value("Curve", "Boost"))
                        .foregroundStyle(Palette.accent)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                }
                if let chip {
                    let x = min(max(chip, Self.domain.lowerBound), Self.domain.upperBound)
                    RuleMark(x: .value("Now", x))
                        .foregroundStyle(Color.secondary.opacity(0.35))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
                    PointMark(x: .value("Now", x), y: .value("Fan speed", currentRPM ?? fan.actual))
                        .symbolSize(90)
                        .foregroundStyle(Palette.accent)
                        .annotation(position: .top, spacing: 4) {
                            Text("now")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(Palette.accent)
                        }
                }
            }
            .chartXScale(domain: Self.domain)
            .chartYScale(domain: 0...(fan.maximum * 1.08))
            .chartXAxis {
                AxisMarks(values: [40, 50, 60, 70, 80, 90, 100]) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(Color.primary.opacity(0.08))
                    AxisValueLabel {
                        if let celsius = value.as(Double.self) {
                            Text(Format.temperature(celsius, unit))
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: [0, 2000, 4000]) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(Color.primary.opacity(0.08))
                    AxisValueLabel {
                        if let rpm = value.as(Double.self) {
                            Text(rpm == 0 ? "off" : "\(Int(rpm / 1000))k")
                        }
                    }
                }
            }
            .frame(height: height)
            .animation(.smooth(duration: 0.35), value: curve)

            HStack(spacing: 16) {
                legend(color: Palette.accent, dashed: false, label: "Boost")
                legend(color: .secondary, dashed: true, label: "macOS (approx.)")
                Spacer()
                Text("Chip temperature →")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private func points(_ rpm: (Double) -> Double) -> [CurvePoint] {
        stride(from: Self.domain.lowerBound, through: Self.domain.upperBound, by: 0.5).map {
            CurvePoint(celsius: $0, rpm: rpm($0))
        }
    }

    private func legend(color: Color, dashed: Bool, label: String) -> some View {
        HStack(spacing: 6) {
            Path { path in
                path.move(to: CGPoint(x: 0, y: 1.5))
                path.addLine(to: CGPoint(x: 16, y: 1.5))
            }
            .stroke(color, style: StrokeStyle(lineWidth: dashed ? 1.5 : 2.5, lineCap: .round, dash: dashed ? [3, 3] : []))
            .frame(width: 16, height: 3)
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
    }
}

/// Temperatures and fan speed over the last few minutes.
struct HistoryChart: View {
    let samples: [HistorySample]
    let unit: TemperatureUnit
    var window: TimeInterval = 600

    private static let colors: KeyValuePairs<String, Color> = [
        "CPU": Color(red: 0.98, green: 0.52, blue: 0.20),
        "GPU": Color(red: 0.62, green: 0.42, blue: 0.95),
        "Palm rest": Color(red: 0.20, green: 0.72, blue: 0.80),
    ]

    var body: some View {
        let now = samples.last?.date ?? Date()
        VStack(alignment: .leading, spacing: 18) {
            Chart {
                ForEach(samples) { sample in
                    let x = sample.date.timeIntervalSince(now)
                    if let cpu = sample.cpu {
                        LineMark(x: .value("Time", x), y: .value("Temperature", display(cpu)), series: .value("Sensor", "CPU"))
                            .foregroundStyle(by: .value("Sensor", "CPU"))
                    }
                    if let gpu = sample.gpu {
                        LineMark(x: .value("Time", x), y: .value("Temperature", display(gpu)), series: .value("Sensor", "GPU"))
                            .foregroundStyle(by: .value("Sensor", "GPU"))
                    }
                    if let palm = sample.palmRest {
                        LineMark(x: .value("Time", x), y: .value("Temperature", display(palm)), series: .value("Sensor", "Palm rest"))
                            .foregroundStyle(by: .value("Sensor", "Palm rest"))
                    }
                }
            }
            .chartForegroundStyleScale(Self.colors)
            .chartXScale(domain: -window...0)
            .chartYScale(domain: temperatureDomain)
            .chartXAxis {
                AxisMarks(values: timeMarks) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(Color.primary.opacity(0.08))
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(Color.primary.opacity(0.08))
                    AxisValueLabel {
                        if let degrees = value.as(Double.self) {
                            Text("\(Int(degrees))°").frame(width: 30, alignment: .trailing)
                        }
                    }
                }
            }
            .chartLegend(position: .top, alignment: .leading, spacing: 10)
            .frame(height: 130)

            Chart(samples) { sample in
                let x = sample.date.timeIntervalSince(now)
                AreaMark(x: .value("Time", x), y: .value("Fan speed", sample.fanRPM))
                    .foregroundStyle(LinearGradient(colors: [Palette.accent.opacity(0.35), Palette.accent.opacity(0.03)],
                                                    startPoint: .top, endPoint: .bottom))
                LineMark(x: .value("Time", x), y: .value("Fan speed", sample.fanRPM))
                    .foregroundStyle(Palette.accent)
                    .lineStyle(StrokeStyle(lineWidth: 1.5))
            }
            .chartXScale(domain: -window...0)
            .chartYScale(domain: 0...max(6000, samples.map(\.fanRPM).max() ?? 0))
            .chartXAxis {
                AxisMarks(values: timeMarks) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(Color.primary.opacity(0.08))
                    AxisValueLabel(anchor: anchor(for: value.as(Double.self) ?? 0)) {
                        if let seconds = value.as(Double.self) {
                            Text(timeLabel(seconds))
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: [0, 3000]) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(Color.primary.opacity(0.08))
                    AxisValueLabel {
                        if let rpm = value.as(Double.self) {
                            Text(rpm == 0 ? "0" : "\(Int(rpm / 1000))k").frame(width: 30, alignment: .trailing)
                        }
                    }
                }
            }
            .frame(height: 80)
            .overlay(alignment: .topLeading) {
                Label("Fan speed", systemImage: "fan.fill")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 34)
            }
        }
    }

    private var timeMarks: [Double] {
        [-window, -window / 2, 0]
    }

    private var temperatureDomain: ClosedRange<Double> {
        let values = samples.flatMap { [$0.cpu, $0.gpu, $0.palmRest].compactMap { $0 } }.map(display)
        guard let low = values.min(), let high = values.max() else { return 20...80 }
        let lower = ((low - 4) / 10).rounded(.down) * 10
        let upper = ((high + 4) / 10).rounded(.up) * 10
        return lower...max(upper, lower + 20)
    }

    private func timeLabel(_ seconds: Double) -> String {
        seconds > -1 ? "now" : "\(Int((-seconds / 60).rounded())) min ago"
    }

    private func anchor(for seconds: Double) -> UnitPoint {
        if seconds <= -window + 1 { return .topLeading }
        if seconds > -1 { return .topTrailing }
        return .top
    }

    private func display(_ celsius: Double) -> Double {
        unit == .celsius ? celsius : celsius * 9 / 5 + 32
    }
}
