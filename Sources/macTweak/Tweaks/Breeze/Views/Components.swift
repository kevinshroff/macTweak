import AppKit
import BreezeCore
import SwiftUI

/// A fan glyph that spins in proportion to the real fan speed.
///
/// The rotation is a Core Animation animation, so the window server does the work: spinning
/// costs the app nothing per frame, and speed changes keep the current angle.
struct SpinningFan: NSViewRepresentable {
    var rpm: Double
    var size: CGFloat = 22

    func makeNSView(context: Context) -> SpinnerView {
        SpinnerView()
    }

    func updateNSView(_ view: SpinnerView, context: Context) {
        view.update(size: size, spinning: rpm >= 100, revolutionsPerSecond: rpm * 0.12 / 360)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: SpinnerView, context: Context) -> CGSize? {
        CGSize(width: size, height: size)
    }
}

final class SpinnerView: NSView {
    private let glyph = CALayer()
    private var renderedSize: CGFloat = 0
    private var renderedSpinning: Bool?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        glyph.contentsGravity = .resizeAspect
        layer?.addSublayer(glyph)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        glyph.bounds = bounds
        glyph.position = CGPoint(x: bounds.midX, y: bounds.midY)
        CATransaction.commit()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        redrawGlyph()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        redrawGlyph()
    }

    func update(size: CGFloat, spinning: Bool, revolutionsPerSecond: Double) {
        if size != renderedSize || spinning != renderedSpinning {
            renderedSize = size
            renderedSpinning = spinning
            redrawGlyph()
        }
        setSpeed(spinning ? Float(revolutionsPerSecond) : 0)
    }

    private func redrawGlyph() {
        guard renderedSize > 0,
              let symbol = NSImage(systemSymbolName: "fan.fill", accessibilityDescription: nil)?
                .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: renderedSize, weight: .regular))
        else { return }
        let side = renderedSize
        let spinning = renderedSpinning ?? false
        var colors: [NSColor] = [.secondaryLabelColor, .secondaryLabelColor]
        effectiveAppearance.performAsCurrentDrawingAppearance {
            colors = spinning
                ? [NSColor(Palette.sky), NSColor(Palette.ocean)]
                : [NSColor.secondaryLabelColor.usingColorSpace(.sRGB) ?? .gray, NSColor.secondaryLabelColor.usingColorSpace(.sRGB) ?? .gray]
        }
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            let fit = min(side / symbol.size.width, side / symbol.size.height)
            let drawn = NSSize(width: symbol.size.width * fit, height: symbol.size.height * fit)
            symbol.draw(in: NSRect(x: (side - drawn.width) / 2, y: (side - drawn.height) / 2,
                                   width: drawn.width, height: drawn.height))
            NSGraphicsContext.current?.compositingOperation = .sourceIn
            NSGradient(colors: colors)?.draw(in: rect, angle: -45)
            return true
        }
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        glyph.contentsScale = scale
        glyph.contents = image.layerContents(forContentsScale: scale)
        CATransaction.commit()
    }

    /// Changes speed while keeping the current angle, using the layer's own timeline.
    private func setSpeed(_ revolutionsPerSecond: Float) {
        if glyph.animation(forKey: "spin") == nil {
            let spin = CABasicAnimation(keyPath: "transform.rotation.z")
            spin.fromValue = 0
            spin.toValue = -2 * Double.pi
            spin.duration = 1
            spin.repeatCount = .infinity
            spin.isRemovedOnCompletion = false
            glyph.add(spin, forKey: "spin")
        }
        guard abs(glyph.speed - revolutionsPerSecond) > 0.0001 else { return }
        let now = CACurrentMediaTime()
        let elapsed = glyph.convertTime(now, from: nil)
        glyph.speed = revolutionsPerSecond
        glyph.timeOffset = elapsed
        glyph.beginTime = now
    }
}

/// A 270° gauge with the temperature in the middle.
struct TemperatureRing: View {
    let celsius: Double?
    let unit: TemperatureUnit
    let caption: String
    var lineWidth: CGFloat = 12
    var fontSize: CGFloat = 42

    private static let range = 30.0...105.0

    private var fraction: Double {
        guard let celsius else { return 0 }
        return min(max((celsius - Self.range.lowerBound) / (Self.range.upperBound - Self.range.lowerBound), 0), 1)
    }

    var body: some View {
        ZStack {
            Circle()
                .trim(from: 0, to: 0.75)
                .stroke(Color.primary.opacity(0.08), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(135))
            Circle()
                .trim(from: 0, to: 0.75 * fraction)
                .stroke(
                    AngularGradient(gradient: Palette.ringGradient(range: Self.range), center: .center,
                                    startAngle: .degrees(0), endAngle: .degrees(270)),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(135))
            VStack(spacing: 0) {
                Text(Format.temperature(celsius, unit))
                    .font(.system(size: fontSize, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: celsius ?? 0))
                Text(caption)
                    .font(.system(size: max(10, fontSize * 0.28), weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .offset(y: fontSize * 0.05)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(caption) \(Format.temperature(celsius, unit, showUnit: true))")
    }
}

/// An icon, a label and a value on one line.
struct ReadingRow: View {
    let symbol: String
    let title: String
    let value: String
    let color: Color

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 26, height: 26)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(color.opacity(0.14)))
            Text(title)
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Text(value)
                .font(.system(.body, design: .rounded).weight(.semibold))
                .monospacedDigit()
        }
    }
}

/// Horizontal bar for fan speed, with an optional tick at the target.
struct SpeedBar: View {
    let fraction: Double
    var targetFraction: Double?
    var height: CGFloat = 6

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.08))
                Capsule()
                    .fill(Palette.breeze)
                    .frame(width: fraction > 0.005 ? max(geometry.size.width * fraction, height) : 0)
                if let targetFraction, targetFraction > 0 {
                    RoundedRectangle(cornerRadius: 1)
                        .fill(Color.primary.opacity(0.45))
                        .frame(width: 2, height: height + 6)
                        .offset(x: min(max(geometry.size.width * targetFraction - 1, 0), geometry.size.width - 2))
                }
            }
        }
        .frame(height: height)
    }
}

/// One fan: spinning glyph, live speed, and a bar against its maximum.
struct FanRow: View {
    let fan: FanState
    var requested: Double?

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            SpinningFan(rpm: fan.actual, size: 22)
                .frame(width: 42, height: 42)
                .background(Circle().fill(Palette.accent.opacity(fan.isSpinning ? 0.12 : 0.05)))
            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(fan.name)
                        .font(.system(size: 13, weight: .semibold))
                    Spacer(minLength: 8)
                    Text(fan.isSpinning ? Format.rpm(fan.actual) : "Off")
                        .font(.system(size: 20, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText(value: fan.actual))
                        .foregroundStyle(fan.isSpinning ? .primary : .secondary)
                    if fan.isSpinning {
                        Text("rpm")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                }
                SpeedBar(fraction: fan.fraction, targetFraction: targetFraction)
                Text(caption)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
    }

    private var targetFraction: Double? {
        guard let requested, fan.maximum > 0 else { return nil }
        return min(requested / fan.maximum, 1)
    }

    private var caption: String {
        if let requested {
            return "Target \(Format.rpm(requested)) · max \(Format.rpm(fan.maximum))"
        }
        if fan.target > 0 {
            return "macOS target \(Format.rpm(fan.target)) · max \(Format.rpm(fan.maximum))"
        }
        return "Stopped by macOS · max \(Format.rpm(fan.maximum))"
    }
}

struct StatusPill: View {
    let status: StatusSummary

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)
            Text(status.title)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Capsule().fill(color.opacity(0.14)))
        .animation(.smooth, value: status)
    }

    private var color: Color {
        switch status.tone {
        case .neutral: return .secondary
        case .active: return Palette.accent
        case .warning: return .orange
        case .danger: return .red
        }
    }
}

/// The four big mode buttons.
struct ModePicker: View {
    @Environment(AppModel.self) private var model
    var compact = false

    var body: some View {
        HStack(spacing: compact ? 8 : 10) {
            ForEach(FanMode.allCases) { mode in
                ModeTile(mode: mode,
                         selected: model.activeMode == mode,
                         compact: compact) {
                    withAnimation(.smooth(duration: 0.25)) { model.setMode(mode) }
                }
            }
        }
    }
}

struct ModeTile: View {
    let mode: FanMode
    let selected: Bool
    var compact = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: compact ? .center : .leading, spacing: compact ? 6 : 8) {
                Image(systemName: mode.symbol)
                    .font(.system(size: compact ? 14 : 16, weight: .semibold))
                    .foregroundStyle(selected ? AnyShapeStyle(.white) : AnyShapeStyle(Palette.accent))
                    .frame(width: compact ? 30 : 34, height: compact ? 30 : 34)
                    .background(
                        Circle().fill(selected ? AnyShapeStyle(Palette.breeze) : AnyShapeStyle(Palette.accent.opacity(0.12)))
                    )
                VStack(alignment: compact ? .center : .leading, spacing: 2) {
                    Text(mode.title)
                        .font(.system(size: compact ? 12 : 14, weight: .semibold))
                    if !compact {
                        Text(mode.subtitle)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: compact ? .center : .leading)
            .padding(.vertical, compact ? 10 : 14)
            .padding(.horizontal, compact ? 6 : 14)
            .background(
                RoundedRectangle(cornerRadius: compact ? 12 : 14, style: .continuous)
                    .fill(selected ? Palette.accent.opacity(0.12) : Color.primary.opacity(hovering ? 0.06 : 0.035))
            )
            .overlay(
                RoundedRectangle(cornerRadius: compact ? 12 : 14, style: .continuous)
                    .strokeBorder(selected ? Palette.accent.opacity(0.8) : Color.primary.opacity(0.07), lineWidth: selected ? 1.5 : 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel("\(mode.title): \(mode.subtitle)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// One line saying which power source's mode is shown, and what changes when it switches.
struct PowerSourceHint: View {
    @Environment(AppModel.self) private var model
    var compact = false

    var body: some View {
        if let batteryMode = model.settings.batteryMode, model.hasBattery {
            let text = model.onBattery
                ? "On battery. Switches to \(model.settings.mode.title) when plugged in."
                : "Plugged in. Switches to \(batteryMode.title) on battery."
            Label(text, systemImage: model.onBattery ? "battery.50percent" : "powerplug.fill")
                .font(.system(size: compact ? 11 : 12))
                .foregroundStyle(.secondary)
                .labelStyle(.titleAndIcon)
        }
    }
}

/// Explains and fixes anything stopping Breeze from controlling the fans.
struct HelperBanner: View {
    @Environment(AppModel.self) private var model
    var compact = false

    var body: some View {
        switch model.helperState {
        case .notInstalled:
            banner(symbol: "lock.fill", tint: Palette.accent,
                   title: "One-time setup",
                   message: "Breeze needs a small helper to change fan speeds. macOS will ask for your password once.",
                   action: "Install Helper") { model.installHelper() }
        case .installing:
            progress("Waiting for your password…")
        case .updating:
            progress("Updating the fan helper…")
        case .unreachable:
            banner(symbol: "exclamationmark.triangle.fill", tint: .orange,
                   title: "Fan helper isn't responding",
                   message: "Reinstalling it usually fixes this.",
                   action: "Reinstall") { model.installHelper() }
        case .failed(let message):
            banner(symbol: "exclamationmark.triangle.fill", tint: .orange,
                   title: "Fan control is unavailable",
                   message: message,
                   action: "Reinstall Helper") { model.installHelper() }
        case .checking, .ready:
            EmptyView()
        }
    }

    private func banner(symbol: String, tint: Color, title: String, message: String,
                        action: String, perform: @escaping () -> Void) -> some View {
        HStack(alignment: compact ? .top : .center, spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 30, height: 30)
                .background(Circle().fill(tint.opacity(0.14)))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(message)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if compact {
                    Button(action, action: perform)
                        .controlSize(.small)
                        .padding(.top, 4)
                }
            }
            if !compact {
                Spacer(minLength: 12)
                Button(action, action: perform)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(compact ? 10 : 14)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(tint.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(tint.opacity(0.25)))
    }

    private func progress(_ text: String) -> some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.small)
            Text(text).font(.system(size: 12)).foregroundStyle(.secondary)
            Spacer()
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.04)))
    }
}
