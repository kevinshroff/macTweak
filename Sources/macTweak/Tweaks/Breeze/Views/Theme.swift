import AppKit
import BreezeCore
import SwiftUI

enum Format {
    static func temperature(_ celsius: Double?, _ unit: TemperatureUnit, showUnit: Bool = false) -> String {
        guard let celsius else { return "–" }
        let value = unit == .celsius ? celsius : celsius * 9 / 5 + 32
        return "\(Int(value.rounded()))" + (showUnit ? unit.label : "°")
    }

    static func rpm(_ value: Double) -> String {
        Int(value.rounded()).formatted()
    }

    /// "2.5k" style, for tight spaces like the menu bar.
    static func compactRPM(_ value: Double) -> String {
        value < 1000 ? "\(Int(value.rounded()))" : String(format: "%.1fk", value / 1000)
    }

    static func percent(_ fraction: Double) -> String {
        "\(Int((fraction * 100).rounded()))%"
    }
}

enum Palette {
    static let sky = Color(red: 0.33, green: 0.78, blue: 0.98)
    static let ocean = Color(red: 0.18, green: 0.45, blue: 0.96)
    static let accent = Color(red: 0.16, green: 0.55, blue: 0.98)
    static let breeze = LinearGradient(colors: [sky, ocean], startPoint: .topLeading, endPoint: .bottomTrailing)

    private struct Stop {
        let celsius: Double
        let rgb: (Double, Double, Double)
    }

    private static let teal = (0.20, 0.76, 0.86)
    private static let green = (0.28, 0.78, 0.46)
    private static let yellow = (0.97, 0.76, 0.20)
    private static let orange = (0.98, 0.52, 0.20)
    private static let red = (0.93, 0.26, 0.29)

    private static let chipStops = [Stop(celsius: 38, rgb: teal), Stop(celsius: 55, rgb: green), Stop(celsius: 70, rgb: yellow),
                                    Stop(celsius: 84, rgb: orange), Stop(celsius: 96, rgb: red)]
    private static let touchStops = [Stop(celsius: 27, rgb: teal), Stop(celsius: 31, rgb: green), Stop(celsius: 34, rgb: yellow),
                                     Stop(celsius: 37, rgb: orange), Stop(celsius: 40, rgb: red)]

    /// Colour for a chip (CPU/GPU) temperature.
    static func chip(_ celsius: Double?) -> Color {
        celsius.map { interpolate(chipStops, $0) } ?? .secondary
    }

    /// Colour for a surface temperature like the palm rest, on a much tighter scale.
    static func touch(_ celsius: Double?) -> Color {
        celsius.map { interpolate(touchStops, $0) } ?? .secondary
    }

    /// The window's background wash: calm blue normally, warming only when the chip runs hot.
    static func wash(_ celsius: Double?) -> Color {
        guard let celsius, celsius >= 75 else { return sky }
        return celsius >= 90 ? color(chipStops[4]) : color(chipStops[3])
    }

    /// Chip colours positioned along a gauge that spans `range`.
    static func ringGradient(range: ClosedRange<Double>) -> Gradient {
        let span = range.upperBound - range.lowerBound
        return Gradient(stops: chipStops.map {
            Gradient.Stop(color: color($0), location: min(max(($0.celsius - range.lowerBound) / span, 0), 1))
        })
    }

    private static func color(_ stop: Stop) -> Color {
        Color(red: stop.rgb.0, green: stop.rgb.1, blue: stop.rgb.2)
    }

    private static func interpolate(_ stops: [Stop], _ celsius: Double) -> Color {
        guard let first = stops.first, let last = stops.last else { return .secondary }
        if celsius <= first.celsius { return color(first) }
        if celsius >= last.celsius { return color(last) }
        for (lower, upper) in zip(stops, stops.dropFirst()) where celsius <= upper.celsius {
            let t = (celsius - lower.celsius) / (upper.celsius - lower.celsius)
            return Color(red: lower.rgb.0 + (upper.rgb.0 - lower.rgb.0) * t,
                         green: lower.rgb.1 + (upper.rgb.1 - lower.rgb.1) * t,
                         blue: lower.rgb.2 + (upper.rgb.2 - lower.rgb.2) * t)
        }
        return color(last)
    }
}

extension FanMode {
    var title: String {
        switch self {
        case .automatic: return "Auto"
        case .boost: return "Boost"
        case .fixed: return "Fixed"
        case .max: return "Max"
        }
    }

    var subtitle: String {
        switch self {
        case .automatic: return "macOS decides"
        case .boost: return "Cooler, still smart"
        case .fixed: return "One steady speed"
        case .max: return "Full blast"
        }
    }

    var symbol: String {
        switch self {
        case .automatic: return "laptopcomputer"
        case .boost: return "wind"
        case .fixed: return "gauge.with.dots.needle.50percent"
        case .max: return "tornado"
        }
    }

    var needsHelper: Bool { self != .automatic }
}

enum BoostLevel {
    static func name(_ strength: Double) -> String {
        switch strength {
        case ..<0.3: return "Gentle"
        case ..<0.6: return "Balanced"
        case ..<0.85: return "Strong"
        default: return "Maximum"
        }
    }
}

struct CardStyle: ViewModifier {
    var padding: CGFloat = 16

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
                    .shadow(color: .black.opacity(0.05), radius: 8, y: 2)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.07))
            )
    }
}

extension View {
    func card(padding: CGFloat = 16) -> some View {
        modifier(CardStyle(padding: padding))
    }
}

/// Small uppercase label used above sections.
struct SectionLabel: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 11, weight: .semibold))
            .tracking(0.6)
            .foregroundStyle(.secondary)
    }
}
