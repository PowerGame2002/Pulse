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

/// Draws the line itself, frame by frame, on Core Animation shape layers.
///
/// The chart runs one sample interval behind real time: between two samples
/// the newest segment grows from the last value toward the next one, the
/// whole line glides left continuously, and the vertical range eases toward
/// its target every frame, so nothing ever jumps. It redraws at up to 30 fps
/// and only while its window is visible.
final class SparkLayerView: NSView {
    private struct State {
        var series: [SparkSeries]
        var domain: ClosedRange<Double>?
        var window: TimeInterval
        var interval: TimeInterval
        var fill: Bool
    }

    private var strokes: [CAShapeLayer] = []
    // Plain translucent fills: a gradient through a mask layer means an
    // offscreen pass per frame, which costs real CPU on Intel Macs.
    private var fills: [CAShapeLayer] = []
    private var state: State?
    private var range: ClosedRange<Double>?
    private var lastFrame: CFTimeInterval = 0
    private var occlusionObserver: NSObjectProtocol?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    isolated deinit {
        FrameClock.shared.unsubscribe(self)
        if let occlusionObserver { NotificationCenter.default.removeObserver(occlusionObserver) }
    }

    override var isFlipped: Bool { false }

    func update(series: [SparkSeries], domain: ClosedRange<Double>?, window: TimeInterval,
                interval: TimeInterval, fill: Bool) {
        state = State(series: series, domain: domain, window: window, interval: interval, fill: fill)
        if !FrameClock.shared.isSubscribed(self) { drawFrame() }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let occlusionObserver { NotificationCenter.default.removeObserver(occlusionObserver) }
        occlusionObserver = nil
        guard let window else {
            stopLink()
            return
        }
        occlusionObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.syncLink() }
        }
        syncLink()
    }

    override func layout() {
        super.layout()
        drawFrame()
    }

    private func syncLink() {
        let visible = window?.occlusionState.contains(.visible) ?? false
        if visible {
            FrameClock.shared.subscribe(self) { [weak self] in self?.drawFrame() }
        } else {
            stopLink()
        }
    }

    private func stopLink() {
        FrameClock.shared.unsubscribe(self)
    }

    private func drawFrame() {
        guard let state, bounds.width > 0, bounds.height > 0 else { return }
        let size = bounds.size
        // One interval behind, so the next real point is always known.
        let now = Date().addingTimeInterval(-state.interval)
        let start = now.addingTimeInterval(-state.window)

        // Values on screen (plus the point just off each edge).
        var visibleValues: [Double] = []
        var clipped: [[HistoryPoint]] = []
        for line in state.series {
            var points: [HistoryPoint] = []
            let all = line.points
            for (index, point) in all.enumerated() {
                if point.time < start, index + 1 < all.count, all[index + 1].time < start { continue }
                if point.time > now {
                    // The growing tip: interpolate toward the next sample.
                    if let previous = points.last, point.time > previous.time {
                        let share = now.timeIntervalSince(previous.time) / point.time.timeIntervalSince(previous.time)
                        let value = previous.value + (point.value - previous.value) * min(max(share, 0), 1)
                        points.append(HistoryPoint(time: now, value: value))
                    }
                    break
                }
                points.append(point)
            }
            clipped.append(points)
            visibleValues += points.map(\.value)
        }

        // Ease the vertical range toward its target, frame-rate independent.
        let target: ClosedRange<Double> = state.domain ?? {
            let low = visibleValues.min() ?? 0
            let high = visibleValues.max() ?? 1
            let padding = max((high - low) * 0.15, 0.5)
            return max(0, low - padding)...(high + padding)
        }()
        let timestamp = CACurrentMediaTime()
        let elapsed = lastFrame == 0 ? 1 : min(timestamp - lastFrame, 1)
        lastFrame = timestamp
        if let current = range, state.domain == nil {
            let k = 1 - exp(-elapsed / 0.6)
            range = (current.lowerBound + (target.lowerBound - current.lowerBound) * k)...(current.upperBound + (target.upperBound - current.upperBound) * k)
        } else {
            range = target
        }
        let shown = range ?? target
        let span = max(shown.upperBound - shown.lowerBound, .ulpOfOne)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let scale = window?.backingScaleFactor ?? 2
        while strokes.count < state.series.count {
            let area = CAShapeLayer()
            area.strokeColor = nil
            let stroke = CAShapeLayer()
            stroke.fillColor = nil
            // Big charts get a bolder line.
            stroke.lineWidth = bounds.height > 100 ? 2 : 1.5
            stroke.lineCap = .round
            stroke.lineJoin = .round
            layer?.addSublayer(area)
            layer?.addSublayer(stroke)
            fills.append(area)
            strokes.append(stroke)
        }
        for (index, stroke) in strokes.enumerated() {
            let visible = index < state.series.count && clipped[index].count >= 2
            stroke.isHidden = !visible
            fills[index].isHidden = !(visible && state.fill)
            guard visible else { continue }
            let positions = clipped[index].map { point -> CGPoint in
                let x = size.width - CGFloat(now.timeIntervalSince(point.time) / state.window) * size.width
                let value = min(max(point.value, shown.lowerBound), shown.upperBound)
                let y = CGFloat((value - shown.lowerBound) / span) * (size.height - 2) + 1
                return CGPoint(x: x, y: y)
            }
            let line = Path.monotone(through: positions)
            let color = NSColor(state.series[index].color)
            stroke.frame = bounds
            stroke.contentsScale = scale
            stroke.strokeColor = color.cgColor
            stroke.path = line.cgPath
            if state.fill {
                var area = line
                area.addLine(to: CGPoint(x: positions.last!.x, y: 0))
                area.addLine(to: CGPoint(x: positions.first!.x, y: 0))
                area.closeSubpath()
                let fill = fills[index]
                fill.frame = bounds
                fill.contentsScale = scale
                fill.fillColor = color.withAlphaComponent(0.16).cgColor
                fill.path = area.cgPath
            }
        }
        CATransaction.commit()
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


/// A live reading as text: always the real measured value, in fixed-width
/// digits so it never shifts sideways, with a short cross-fade when it
/// changes instead of a hard cut.
///
/// Given a reading, it follows that sensor's live passes (several a
/// second): each number changes the moment its own value does, not all
/// together once a second. Drawn on a Core Animation text layer, so neither
/// the updates nor the fade rebuild any SwiftUI views.
struct LiveNumber: View {
    enum Style {
        case large, body, callout

        var font: NSFont {
            switch self {
            case .large:
                let base = NSFont.monospacedDigitSystemFont(ofSize: 30, weight: .semibold)
                return NSFont(descriptor: base.fontDescriptor.withDesign(.rounded) ?? base.fontDescriptor, size: 30) ?? base
            case .body:
                return .monospacedDigitSystemFont(ofSize: NSFont.preferredFont(forTextStyle: .title3).pointSize, weight: .semibold)
            case .callout:
                return .monospacedDigitSystemFont(ofSize: NSFont.preferredFont(forTextStyle: .callout).pointSize, weight: .medium)
            }
        }
    }

    let text: String
    var style: Style = .callout
    /// The reading to follow live, and how to format its values.
    var live: (id: String, format: (Double) -> String)?
    /// Shows every new value at once (fan speeds) instead of holding each
    /// value for about a second.
    var continuous = false
    /// Text colour; the label colour when nil.
    var tint: Color?
    @Environment(AppModel.self) private var model

    init(text: String, style: Style = .callout) {
        self.text = text
        self.style = style
    }

    init(_ reading: Reading, formatter: ValueFormatter, style: Style = .callout) {
        self.text = formatter.string(reading.value, unit: reading.unit)
        self.style = style
        let unit = reading.unit
        self.live = (reading.id, { formatter.string($0, unit: unit) })
        self.continuous = unit == .rpm
    }

    init(id: String, value: Double, style: Style = .callout, continuous: Bool = false,
         format: @escaping (Double) -> String) {
        self.text = format(value)
        self.style = style
        self.continuous = continuous
        self.live = (id, format)
    }

    var body: some View {
        let font = style.font
        LiveNumberLabel(text: text, font: font, store: model.store, live: live, continuous: continuous,
                        tint: tint.map { NSColor($0) })
            .alignmentGuide(.firstTextBaseline) { _ in font.ascender }
            .alignmentGuide(.lastTextBaseline) { _ in font.ascender }
    }
}

private struct LiveNumberLabel: NSViewRepresentable {
    let text: String
    let font: NSFont
    let store: SensorStore
    let live: (id: String, format: (Double) -> String)?
    let continuous: Bool
    let tint: NSColor?

    func makeNSView(context: Context) -> LiveNumberView { LiveNumberView() }

    func updateNSView(_ view: LiveNumberView, context: Context) {
        view.holdsValues = !continuous
        view.tint = tint
        view.show(text, font: font)
        view.follow(live, in: store)
    }

    static func dismantleNSView(_ view: LiveNumberView, coordinator: ()) {
        view.follow(nil, in: nil)
    }

}

final class LiveNumberView: NSView {
    private let label = CATextLayer()
    private var text = ""
    var shownText: String { text }
    var tint: NSColor? {
        didSet { if tint != oldValue { render() } }
    }
    private var font = NSFont.systemFont(ofSize: 13)
    private var followedID: String?
    private weak var store: SensorStore?
    /// Each number holds a value for a few seconds before it moves on, so
    /// the overview reads calmly; the holds differ per number and start at
    /// random phases, so numbers never change all together.
    var holdsValues = true
    private let hold = Double.random(in: 0.9...1.3)
    private var holdUntil = CACurrentMediaTime() + Double.random(in: 0...1.2)
    private var pending: String?
    private var holdTimer: Timer?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        label.alignmentMode = .left
        layer?.addSublayer(label)
        // Exactly as wide as the text: SwiftUI sizes the view by its
        // intrinsic size, which follows live values (see `render`).
        setContentHuggingPriority(.required, for: .horizontal)
        setContentHuggingPriority(.required, for: .vertical)
        setContentCompressionResistancePriority(.required, for: .horizontal)
    }

    private var textSize = CGSize.zero

    override var intrinsicContentSize: NSSize { textSize }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Subscribes to a reading's live values (nil stops following).
    func follow(_ live: (id: String, format: (Double) -> String)?, in store: SensorStore?) {
        if let live, let store {
            if live.id != followedID || store !== self.store {
                self.store?.stopObservingLive(owner: self)
            }
            followedID = live.id
            self.store = store
            // Re-register every update: the format may have changed (units).
            let format = live.format
            store.observeLive(live.id, owner: self) { [weak self] value in
                guard let self else { return }
                self.show(format(value), font: self.font)
            }
        } else {
            self.store?.stopObservingLive(owner: self)
            followedID = nil
            self.store = nil
        }
    }

    isolated deinit {
        holdTimer?.invalidate()
    }

    func show(_ newText: String, font newFont: NSFont) {
        let now = CACurrentMediaTime()
        if holdsValues, !text.isEmpty, newFont == font, now < holdUntil {
            // Still holding the current value: remember the newest one.
            pending = newText == text ? nil : newText
            scheduleRelease(at: holdUntil)
            return
        }
        pending = nil
        guard newText != text || newFont != font else { return }
        if !text.isEmpty { holdUntil = now + hold }
        let fade = !text.isEmpty && newFont == font
        text = newText
        font = newFont
        if fade {
            let transition = CATransition()
            transition.type = .fade
            transition.duration = 0.25
            label.add(transition, forKey: "fade")
        }
        render()
    }

    private func scheduleRelease(at time: CFTimeInterval) {
        guard holdTimer == nil else { return }
        let timer = Timer(timeInterval: max(0.05, time - CACurrentMediaTime()), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.holdTimer = nil
                if let pending = self.pending { self.show(pending, font: self.font) }
            }
        }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        holdTimer = timer
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        label.frame = bounds
        label.contentsScale = window?.backingScaleFactor ?? 2
        CATransaction.commit()
        render()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        render()
    }

    private func render() {
        // A live value can be wider or narrower than the last layout: ask
        // for a new one only then (digits are fixed-width, so rarely).
        let size = CGSize(width: ceil((text as NSString).size(withAttributes: [.font: font]).width),
                          height: ceil(font.ascender - font.descender))
        if size != textSize {
            textSize = size
            invalidateIntrinsicContentSize()
        }
        let base = tint ?? .labelColor
        var color = base.cgColor
        effectiveAppearance.performAsCurrentDrawingAppearance { color = base.cgColor }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        label.string = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
        CATransaction.commit()
    }
}

/// One display link for every live chart and counting number, so they all
/// change in the same frame: the window is composited once per frame, at
/// 15 fps, instead of once for each view on its own schedule.
@MainActor
final class FrameClock: NSObject {
    static let shared = FrameClock()
    private var subscribers: [ObjectIdentifier: () -> Void] = [:]
    private var link: CADisplayLink?

    func subscribe(_ owner: AnyObject, _ handler: @escaping () -> Void) {
        subscribers[ObjectIdentifier(owner)] = handler
        startIfNeeded()
    }

    func unsubscribe(_ owner: AnyObject) {
        subscribers[ObjectIdentifier(owner)] = nil
        if subscribers.isEmpty {
            link?.invalidate()
            link = nil
        }
    }

    func isSubscribed(_ owner: AnyObject) -> Bool { subscribers[ObjectIdentifier(owner)] != nil }

    private func startIfNeeded() {
        guard link == nil, let screen = NSScreen.main else { return }
        let link = screen.displayLink(target: self, selector: #selector(tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 15, preferred: 15)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func tick(_ link: CADisplayLink) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for handler in Array(subscribers.values) { handler() }
        CATransaction.commit()
    }
}
