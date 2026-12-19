import Charts
import PulseCore
import SwiftUI

// MARK: - Colours

extension HeatLevel {
    var color: Color {
        switch self {
        case .cool: Color(red: 0.20, green: 0.75, blue: 0.90)
        case .normal: Color(red: 0.25, green: 0.80, blue: 0.45)
        case .warm: Color(red: 0.98, green: 0.72, blue: 0.20)
        case .hot: Color(red: 0.95, green: 0.30, blue: 0.30)
        }
    }
}

enum Palette {
    static func accent(for category: DeviceCategory) -> Color {
        switch category {
        case .cpu: Color(red: 0.36, green: 0.55, blue: 1.00)
        case .gpu: Color(red: 0.62, green: 0.42, blue: 0.98)
        case .memory: Color(red: 0.20, green: 0.78, blue: 0.70)
        case .storage, .volume: Color(red: 0.98, green: 0.58, blue: 0.25)
        case .battery: Color(red: 0.30, green: 0.80, blue: 0.40)
        case .fans: Color(red: 0.30, green: 0.70, blue: 0.95)
        case .network: Color(red: 0.95, green: 0.40, blue: 0.60)
        case .system: Color(red: 0.60, green: 0.62, blue: 0.68)
        }
    }
}

// MARK: - Sparkline

/// One line of a sparkline.
struct SparkSeries {
    var points: [HistoryPoint]
    var color: Color
}

/// A small, smoothly scrolling chart of recent history.
///
/// The line is built once per sample as a Core Animation shape that is one
/// update interval wider than the view; a linear layer animation then slides
/// it left by that interval. The newest sample enters from the right edge and
/// the line glides continuously, and the per-frame work happens on the
/// render server, so it costs no main-thread time and cannot stutter.
struct Sparkline: View {
    var series: [SparkSeries]
    var domain: ClosedRange<Double>?
    /// Seconds of history across the width.
    var window: TimeInterval = 300
    /// Area fill under the line (single series only).
    var fill = true
    /// Live scrolling; off for snapshots rendered to an image.
    var animated = true

    @Environment(\.sampleInterval) private var interval

    init(points: [HistoryPoint], color: Color, domain: ClosedRange<Double>? = nil,
         window: TimeInterval = 300, animated: Bool = true) {
        self.series = [SparkSeries(points: points, color: color)]
        self.domain = domain
        self.window = window
        self.animated = animated
    }

    init(series: [SparkSeries], domain: ClosedRange<Double>? = nil, window: TimeInterval = 300,
         fill: Bool = false, animated: Bool = true) {
        self.series = series
        self.domain = domain
        self.window = window
        self.fill = fill
        self.animated = animated
    }

    var body: some View {
        if series.allSatisfy({ $0.points.count < 2 }) {
            Rectangle().fill(.quaternary.opacity(0.3)).frame(height: 1)
                .frame(maxHeight: .infinity, alignment: .bottom)
        } else if animated {
            SparkLayer(series: series, domain: domain, window: window, interval: interval,
                       fill: fill && series.count == 1)
        } else {
            // ImageRenderer cannot capture layers: draw a still with Canvas.
            Canvas { context, size in
                let paths = SparkGeometry(series: series, domain: domain, window: window, lead: 0,
                                          size: size, flipped: true)
                for (index, line) in series.enumerated() {
                    guard let stroke = paths.lines[index] else { continue }
                    if fill && series.count == 1, let area = paths.areas[index] {
                        context.fill(Path(area), with: .linearGradient(
                            Gradient(colors: [line.color.opacity(0.35), line.color.opacity(0.02)]),
                            startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
                    }
                    context.stroke(Path(stroke), with: .color(line.color),
                                   style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                }
            }
        }
    }

    static func autoDomain(_ series: [SparkSeries], from start: Date) -> ClosedRange<Double> {
        let values = series.flatMap { $0.points.filter { $0.time >= start }.map(\.value) }
        let low = values.min() ?? 0
        let high = values.max() ?? 1
        let padding = max((high - low) * 0.15, 0.5)
        return max(0, low - padding)...(high + padding)
    }
}

/// Line and area paths for a sparkline of `size`, `lead` points wider on
/// the right than the visible window.
struct SparkGeometry {
    var lines: [CGPath?] = []
    var areas: [CGPath?] = []
    var range: ClosedRange<Double>

    init(series: [SparkSeries], domain: ClosedRange<Double>?, window: TimeInterval, lead: CGFloat,
         size: CGSize, flipped: Bool, range eased: ClosedRange<Double>? = nil) {
        let end = series.compactMap(\.points.last?.time).max() ?? Date()
        let start = end.addingTimeInterval(-window - 4 * Double(lead > 0 ? 1 : 0) - window * 0.05)
        range = domain ?? eased ?? Sparkline.autoDomain(series, from: end.addingTimeInterval(-window))
        let span = max(range.upperBound - range.lowerBound, .ulpOfOne)
        let width = size.width
        let total = width + lead
        for line in series {
            let positions = line.points.drop { $0.time < start }.map { point -> CGPoint in
                let x = total - (end.timeIntervalSince(point.time) / window) * width
                let value = min(max(point.value, range.lowerBound), range.upperBound)
                let fromBottom = ((value - range.lowerBound) / span) * (size.height - 2) + 1
                return CGPoint(x: x, y: flipped ? size.height - fromBottom : fromBottom)
            }
            guard positions.count >= 2 else {
                lines.append(nil)
                areas.append(nil)
                continue
            }
            let stroke = Path.monotone(through: positions)
            var area = stroke
            let base: CGFloat = flipped ? size.height : 0
            area.addLine(to: CGPoint(x: positions.last!.x, y: base))
            area.addLine(to: CGPoint(x: positions.first!.x, y: base))
            area.closeSubpath()
            lines.append(stroke.cgPath)
            areas.append(area.cgPath)
        }
    }
}

private struct SparkLayer: NSViewRepresentable {
    var series: [SparkSeries]
    var domain: ClosedRange<Double>?
    var window: TimeInterval
    var interval: TimeInterval
    var fill: Bool

    func makeNSView(context: Context) -> SparkLayerView { SparkLayerView() }

    func updateNSView(_ view: SparkLayerView, context: Context) {
        view.update(series: series, domain: domain, window: window, interval: interval, fill: fill)
    }
}

final class SparkLayerView: NSView {
    private let strip = CALayer()
    private var strokes: [CAShapeLayer] = []
    private var fills: [CAGradientLayer] = []
    private var lastNewest: Date?
    private var eased: ClosedRange<Double>?
    private var pending: (series: [SparkSeries], domain: ClosedRange<Double>?, window: TimeInterval,
                          interval: TimeInterval, fill: Bool)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        layer?.addSublayer(strip)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func layout() {
        super.layout()
        if let pending { redraw(pending, restartSlide: false) }
    }

    func update(series: [SparkSeries], domain: ClosedRange<Double>?, window: TimeInterval,
                interval: TimeInterval, fill: Bool) {
        let newest = series.compactMap(\.points.last?.time).max()
        let fresh = newest != lastNewest
        lastNewest = newest
        pending = (series, domain, window, interval, fill)
        redraw(pending!, restartSlide: fresh)
    }

    private func redraw(_ state: (series: [SparkSeries], domain: ClosedRange<Double>?, window: TimeInterval,
                                  interval: TimeInterval, fill: Bool), restartSlide: Bool) {
        let size = bounds.size
        guard size.width > 0, size.height > 0 else { return }
        let lead = size.width * state.interval / state.window
        // Ease the vertical range halfway toward its target on each sample.
        let target = state.domain ?? Sparkline.autoDomain(
            state.series, from: (lastNewest ?? Date()).addingTimeInterval(-state.window))
        if restartSlide, let current = eased {
            eased = (current.lowerBound + (target.lowerBound - current.lowerBound) * 0.5)...(current.upperBound + (target.upperBound - current.upperBound) * 0.5)
        } else if eased == nil || state.domain != nil {
            eased = target
        }
        let geometry = SparkGeometry(series: state.series, domain: state.domain, window: state.window, lead: lead,
                                     size: size, flipped: false, range: eased)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let scale = window?.backingScaleFactor ?? 2
        strip.frame = CGRect(x: 0, y: 0, width: size.width + lead, height: size.height)
        while strokes.count < state.series.count {
            let gradient = CAGradientLayer()
            let mask = CAShapeLayer()
            gradient.mask = mask
            let stroke = CAShapeLayer()
            stroke.fillColor = nil
            stroke.lineWidth = 1.5
            stroke.lineCap = .round
            stroke.lineJoin = .round
            strip.addSublayer(gradient)
            strip.addSublayer(stroke)
            fills.append(gradient)
            strokes.append(stroke)
        }
        for (index, layer) in strokes.enumerated() {
            let visible = index < state.series.count
            layer.isHidden = !visible
            fills[index].isHidden = !(visible && state.fill)
            guard visible else { continue }
            let color = NSColor(state.series[index].color)
            layer.contentsScale = scale
            layer.strokeColor = color.cgColor
            layer.path = geometry.lines[index]
            let gradient = fills[index]
            gradient.frame = strip.bounds
            gradient.colors = [color.withAlphaComponent(0.02).cgColor, color.withAlphaComponent(0.35).cgColor]
            gradient.startPoint = CGPoint(x: 0.5, y: 0)
            gradient.endPoint = CGPoint(x: 0.5, y: 1)
            (gradient.mask as? CAShapeLayer)?.frame = strip.bounds
            (gradient.mask as? CAShapeLayer)?.path = geometry.areas[index]
        }
        CATransaction.commit()

        guard restartSlide else { return }
        strip.removeAnimation(forKey: "slide")
        let slide = CABasicAnimation(keyPath: "transform.translation.x")
        slide.fromValue = 0
        slide.toValue = -lead
        slide.duration = state.interval
        slide.fillMode = .forwards
        slide.isRemovedOnCompletion = false
        // The strip moves a pixel or two per second: a low frame rate is
        // just as smooth and keeps the cost of many live charts small.
        slide.preferredFrameRateRange = CAFrameRateRange(minimum: 8, maximum: 20, preferred: 15)
        strip.add(slide, forKey: "slide")
    }
}

extension Path {
    /// Monotone cubic interpolation (Fritsch–Carlson): smooth, and never
    /// overshoots between samples, so a flat line stays flat.
    static func monotone(through points: [CGPoint]) -> Path {
        var path = Path()
        guard let first = points.first else { return path }
        path.move(to: first)
        let n = points.count
        guard n > 2 else {
            if n == 2 { path.addLine(to: points[1]) }
            return path
        }
        var slopes = [CGFloat](repeating: 0, count: n - 1)
        for i in 0..<(n - 1) {
            let dx = points[i + 1].x - points[i].x
            slopes[i] = dx == 0 ? 0 : (points[i + 1].y - points[i].y) / dx
        }
        var tangents = [CGFloat](repeating: 0, count: n)
        tangents[0] = slopes[0]
        tangents[n - 1] = slopes[n - 2]
        for i in 1..<(n - 1) {
            tangents[i] = slopes[i - 1] * slopes[i] <= 0 ? 0 : (slopes[i - 1] + slopes[i]) / 2
        }
        for i in 0..<(n - 1) where slopes[i] != 0 {
            let a = tangents[i] / slopes[i]
            let b = tangents[i + 1] / slopes[i]
            let h = a * a + b * b
            if h > 9 {
                let t = 3 / h.squareRoot()
                tangents[i] = t * a * slopes[i]
                tangents[i + 1] = t * b * slopes[i]
            }
        }
        for i in 0..<(n - 1) {
            let p0 = points[i], p1 = points[i + 1]
            let dx = (p1.x - p0.x) / 3
            path.addCurve(to: p1,
                          control1: CGPoint(x: p0.x + dx, y: p0.y + tangents[i] * dx),
                          control2: CGPoint(x: p1.x - dx, y: p1.y - tangents[i + 1] * dx))
        }
        return path
    }
}

extension EnvironmentValues {
    /// Seconds between samples; sparklines trail the clock by this much.
    @Entry var sampleInterval: TimeInterval = 1
}

// MARK: - Temperature tile

/// The coloured value tile used in cards and the menu bar.
struct HeatTile: View {
    let text: String
    let level: HeatLevel
    var size: CGFloat = 15

    var body: some View {
        Text(text)
            .font(.system(size: size, weight: .bold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(.white)
            .padding(.horizontal, size * 0.5)
            .padding(.vertical, size * 0.22)
            .background(level.color.gradient, in: RoundedRectangle(cornerRadius: size * 0.4, style: .continuous))
    }
}

// MARK: - Card background

struct CardBackground: ViewModifier {
    var highlighted = false

    func body(content: Content) -> some View {
        content
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(highlighted ? Color.accentColor.opacity(0.8) : Color.primary.opacity(0.07),
                                  lineWidth: highlighted ? 2 : 1)
            )
    }
}

extension View {
    func card(highlighted: Bool = false) -> some View {
        modifier(CardBackground(highlighted: highlighted))
    }
}

// MARK: - Toast

struct ToastView: View {
    let toast: AppModel.Toast

    var body: some View {
        Label(toast.message, systemImage: toast.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
            .font(.callout.weight(.medium))
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(.regularMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(.primary.opacity(0.1)))
            .foregroundStyle(toast.isError ? Color.orange : Color.primary)
            .shadow(color: .black.opacity(0.15), radius: 10, y: 4)
    }
}

