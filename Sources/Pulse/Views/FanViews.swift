import Charts
import PulseCore
import SwiftUI

/// One fan as the fan views need it: current speed and its range.
@MainActor
struct FanInfo: Identifiable {
    let id: String          // reading id of the RPM value, e.g. "fans/fan0"
    let name: String
    let rpm: Double
    let minRPM: Double?
    let maxRPM: Double?
    let color: Color

    /// Share of the fan's own range (min → max), 0...1. Falls back to a
    /// 6000 RPM scale when the SMC does not report the range.
    var fraction: Double {
        let low = minRPM ?? 0
        let high = maxRPM ?? 6000
        guard high > low else { return 0 }
        return ((rpm - low) / (high - low)).clamped(to: 0...1)
    }

    static let palette: [Color] = [
        Color(red: 0.30, green: 0.70, blue: 0.95),
        Color(red: 0.98, green: 0.55, blue: 0.30),
        Color(red: 0.55, green: 0.85, blue: 0.45),
        Color(red: 0.80, green: 0.50, blue: 0.95),
    ]

    static func all(in store: SensorStore, deviceID: String) -> [FanInfo] {
        let readings = store.readings(of: deviceID)
        let speeds = readings.filter { $0.kind == .fan && $0.parentID == nil && $0.unit == .rpm }
        return speeds.enumerated().map { index, reading in
            FanInfo(id: reading.id, name: L10n.fanName(reading.name), rpm: reading.value,
                    minRPM: store.reading("\(reading.id).min")?.value,
                    maxRPM: store.reading("\(reading.id).max")?.value,
                    color: palette[index % palette.count])
        }
    }
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}

/// Speed level of a fan, for the colour of its gauge.
private func fanLevelColor(_ fraction: Double) -> Color {
    switch fraction {
    case ..<0.35: HeatLevel.cool.color
    case ..<0.65: HeatLevel.normal.color
    case ..<0.85: HeatLevel.warm.color
    default: HeatLevel.hot.color
    }
}

// MARK: - Spinning icon

/// A fan icon that turns at a speed proportional to the real RPM (scaled
/// down, so it reads as motion rather than flicker).
///
/// The rotation runs as a Core Animation on the render server, not in
/// SwiftUI: main-thread work such as a chart update cannot make it stutter.
struct SpinningFan: View {
    let rpm: Double
    var color: Color
    var size: CGFloat = 22

    var body: some View {
        FanRotor(turnsPerSecond: rpm / 2000, color: NSColor(color), glyphSize: size * 0.62)
            .frame(width: size, height: size)
            .background(color.opacity(0.14), in: Circle())
            .accessibilityHidden(true)
    }
}

private struct FanRotor: NSViewRepresentable {
    let turnsPerSecond: Double
    let color: NSColor
    let glyphSize: CGFloat

    func makeNSView(context: Context) -> RotorView {
        RotorView()
    }

    func updateNSView(_ view: RotorView, context: Context) {
        view.configure(color: color, glyphSize: glyphSize)
        view.setSpeed(turnsPerSecond)
    }
}

final class RotorView: NSView {
    private let rotor = CALayer()
    private var speed = 0.0
    private var glyphKey = ""

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.addSublayer(rotor)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        rotor.bounds = bounds
        rotor.position = CGPoint(x: bounds.midX, y: bounds.midY)
        rotor.contentsScale = window?.backingScaleFactor ?? 2
        CATransaction.commit()
    }

    func configure(color: NSColor, glyphSize: CGFloat) {
        let key = "\(color)-\(glyphSize)"
        guard key != glyphKey else { return }
        glyphKey = key
        let configuration = NSImage.SymbolConfiguration(pointSize: glyphSize, weight: .semibold)
            .applying(.init(paletteColors: [color]))
        let image = NSImage(systemSymbolName: "fan.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration)
        rotor.contents = image
        rotor.contentsGravity = .center
    }

    /// Changes speed without a jump: the new spin starts from the angle the
    /// rotor is showing right now.
    func setSpeed(_ turnsPerSecond: Double) {
        let target = max(0, turnsPerSecond)
        // Ignore tiny RPM jitter, so the spin is not restarted every sample.
        guard abs(target - speed) > max(0.02, speed * 0.03) || (target == 0) != (speed == 0) else { return }
        speed = target
        let angle = (rotor.presentation()?.value(forKeyPath: "transform.rotation.z") as? Double) ?? 0
        rotor.removeAnimation(forKey: "spin")
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        rotor.setValue(angle, forKeyPath: "transform.rotation.z")
        CATransaction.commit()
        guard target > 0 else { return }
        let spin = CABasicAnimation(keyPath: "transform.rotation.z")
        // Clockwise in a flipped view means a growing angle.
        spin.fromValue = angle
        spin.toValue = angle + 2 * Double.pi
        spin.duration = 1 / target
        spin.repeatCount = .infinity
        spin.isRemovedOnCompletion = false
        spin.preferredFrameRateRange = CAFrameRateRange(minimum: 20, maximum: 30, preferred: 30)
        rotor.add(spin, forKey: "spin")
    }
}

// MARK: - Speed gauge

/// Horizontal bar of the fan's position inside its min-max range.
struct FanGauge: View {
    let fan: FanInfo
    @Environment(\.sampleInterval) private var interval

    var body: some View {
        LevelBar(fraction: fan.fraction, start: NSColor(fan.color.opacity(0.7)),
                 end: NSColor(fanLevelColor(fan.fraction)), duration: interval)
            .frame(height: 7)
    }
}

/// A capsule bar whose fill glides to each new level over one sample
/// interval, animated by Core Animation (no SwiftUI animation frames).
private struct LevelBar: NSViewRepresentable {
    let fraction: Double
    let start: NSColor
    let end: NSColor
    let duration: TimeInterval

    func makeNSView(context: Context) -> LevelBarView { LevelBarView() }

    func updateNSView(_ view: LevelBarView, context: Context) {
        view.update(fraction: fraction, start: start, end: end, duration: duration)
    }
}

final class LevelBarView: NSView {
    private let track = CALayer()
    private let fill = CAGradientLayer()
    private var fraction = 0.0
    private var configured = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.addSublayer(track)
        layer?.addSublayer(fill)
        fill.startPoint = CGPoint(x: 0, y: 0.5)
        fill.endPoint = CGPoint(x: 1, y: 0.5)
        fill.anchorPoint = CGPoint(x: 0, y: 0.5)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func update(fraction: Double, start: NSColor, end: NSColor, duration: TimeInterval) {
        CATransaction.begin()
        CATransaction.setAnimationDuration(configured ? duration : 0)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .linear))
        CATransaction.setDisableActions(!configured)
        fill.colors = [start.cgColor, end.cgColor]
        self.fraction = fraction
        fill.bounds.size.width = fillWidth
        CATransaction.commit()
        configured = true
    }

    private var fillWidth: CGFloat { max(6, bounds.width * fraction) }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let radius = bounds.height / 2
        track.frame = bounds
        track.cornerRadius = radius
        fill.cornerRadius = radius
        fill.bounds = CGRect(x: 0, y: 0, width: fillWidth, height: bounds.height)
        fill.position = CGPoint(x: 0, y: bounds.midY)
        CATransaction.commit()
        updateTrackColor()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateTrackColor()
    }

    private func updateTrackColor() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            track.backgroundColor = NSColor.labelColor.withAlphaComponent(0.08).cgColor
        }
    }
}

// MARK: - Overview card

struct FanCard: View {
    @Environment(AppModel.self) private var model
    let device: Device

    var body: some View {
        let store = model.store
        let formatter = model.settings.formatter
        let fans = FanInfo.all(in: store, deviceID: device.id)
        let accent = Palette.accent(for: .fans)
        let average = fans.isEmpty ? 0 : fans.map(\.fraction).reduce(0, +) / Double(fans.count)

        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: DeviceCategory.fans.symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(accent)
                    .frame(width: 30, height: 30)
                    .background(accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.t(.fansTitle)).font(.headline)
                    Text(String(format: L10n.t(.fanCount), fans.count))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                HeatTile(text: "\(Int((average * 100).rounded()))%", level: fanLevel(average))
                    .help(L10n.t(.fanAverageHelp))
            }

            VStack(spacing: 10) {
                ForEach(fans) { fan in
                    HStack(spacing: 10) {
                        SpinningFan(rpm: fan.rpm, color: fan.color)
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(fan.name).font(.callout.weight(.medium)).lineLimit(1)
                                Spacer()
                                LiveNumber(id: fan.id, value: fan.rpm, continuous: true) { formatter.string($0, unit: .rpm) }
                            }
                            FanGauge(fan: fan)
                        }
                    }
                }
            }

            Sparkline(series: fans.map { SparkSeries(points: store.history(for: $0.id, last: 310), color: $0.color) },
                      window: 300)
                .frame(height: 54)
        }
        .padding(16)
        .frame(minHeight: 214, alignment: .top)
        .card()
        .contentShape(RoundedRectangle(cornerRadius: 14))
    }

    private func fanLevel(_ fraction: Double) -> HeatLevel {
        switch fraction {
        case ..<0.35: .cool
        case ..<0.65: .normal
        case ..<0.85: .warm
        default: .hot
        }
    }
}

// MARK: - Chart with every fan

/// All fans on one chart, one coloured line each.
struct FanChart: View {
    @Environment(AppModel.self) private var model
    let fans: [FanInfo]
    var seconds: TimeInterval = 900
    var compact = false

    @State private var hover: Date?

    private struct Point: Identifiable {
        let fan: String
        let time: Date
        let rpm: Double
        var id: String { "\(fan)-\(time.timeIntervalSince1970)" }
    }

    var body: some View {
        let store = model.store
        let points = fans.flatMap { fan in
            store.history(for: fan.id, last: seconds).map { Point(fan: fan.name, time: $0.time, rpm: $0.value) }
        }
        let colors = fans.map(\.color)
        let names = fans.map(\.name)
        let ceiling = max(fans.compactMap(\.maxRPM).max() ?? 0, points.map(\.rpm).max() ?? 0) * 1.05
        // The card's mini chart zooms to the recent values, so a change shows.
        let low = points.map(\.rpm).min() ?? 0
        let high = points.map(\.rpm).max() ?? 1000
        let domain = compact ? max(0, low - 250)...(high + 250) : 0...max(ceiling, 1000)

        Chart {
            ForEach(points) { point in
                LineMark(x: .value("Time", point.time), y: .value("RPM", point.rpm),
                         series: .value("Fan", point.fan))
                    .foregroundStyle(by: .value("Fan", point.fan))
                    .lineStyle(StrokeStyle(lineWidth: compact ? 1.5 : 2, lineCap: .round))
                    .interpolationMethod(.monotone)
            }
            if !compact {
                ForEach(Array(fans.enumerated()), id: \.element.id) { index, fan in
                    if let maxRPM = fan.maxRPM {
                        // Labels alternate sides so close limits do not overlap.
                        RuleMark(y: .value("Max", maxRPM))
                            .foregroundStyle(fan.color.opacity(0.45))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                            .annotation(position: index.isMultiple(of: 2) ? .top : .bottom,
                                        alignment: index.isMultiple(of: 2) ? .leading : .trailing) {
                                Text("\(fan.name) max · \(Int(maxRPM))")
                                    .font(.caption2).foregroundStyle(fan.color.opacity(0.9))
                            }
                    }
                }
                if let hover {
                    RuleMark(x: .value("Time", hover))
                        .foregroundStyle(.secondary.opacity(0.5))
                        .annotation(position: .top, overflowResolution: .init(x: .fit, y: .disabled)) {
                            hoverLabel(at: hover, points: points)
                        }
                }
            }
        }
        .chartForegroundStyleScale(domain: names, range: colors)
        .chartYScale(domain: domain)
        .chartLegend(compact ? .hidden : .visible)
        .chartXAxis(compact ? .hidden : .automatic)
        .chartYAxis {
            if !compact {
                AxisMarks(position: .leading) { value in
                    AxisGridLine().foregroundStyle(.quaternary)
                    AxisValueLabel {
                        if let rpm = value.as(Double.self) { Text(rpm >= 1000 ? "\(Int(rpm / 100) * 100)" : "\(Int(rpm))") }
                    }
                }
            }
        }
        .chartOverlay { proxy in
            if !compact {
                GeometryReader { geometry in
                    Rectangle().fill(.clear).contentShape(Rectangle())
                        .onContinuousHover { phase in
                            switch phase {
                            case .active(let location):
                                guard let frame = proxy.plotFrame.map({ geometry[$0] }) else { return }
                                hover = proxy.value(atX: location.x - frame.origin.x)
                            case .ended:
                                hover = nil
                            }
                        }
                }
            }
        }
    }

    private func hoverLabel(at date: Date, points: [Point]) -> some View {
        let formatter = model.settings.formatter
        let nearest = Dictionary(grouping: points, by: \.fan).compactMapValues { series in
            series.min { abs($0.time.timeIntervalSince(date)) < abs($1.time.timeIntervalSince(date)) }
        }
        return VStack(alignment: .leading, spacing: 2) {
            ForEach(fans) { fan in
                if let point = nearest[fan.name] {
                    HStack(spacing: 5) {
                        Circle().fill(fan.color).frame(width: 7, height: 7)
                        Text("\(fan.name): \(formatter.string(point.rpm, unit: .rpm))")
                    }
                }
            }
            Text(date, format: .dateTime.hour().minute().second()).foregroundStyle(.secondary)
        }
        .font(.caption)
        .padding(6)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
    }
}

// MARK: - Detail sheet

struct FanDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let deviceID: String

    var body: some View {
        let store = model.store
        let formatter = model.settings.formatter
        let fans = FanInfo.all(in: store, deviceID: deviceID)
        // The sheet grows with the control section: scroll instead of
        // running past the window's top and bottom edge.
        VStack(spacing: 0) {
        HStack {
            Label(L10n.t(.fansTitle), systemImage: DeviceCategory.fans.symbol)
                .font(.title2.weight(.semibold))
            Spacer()
            Button(L10n.t(.close)) { dismiss() }.keyboardShortcut(.cancelAction)
        }
        .padding([.horizontal, .top], 24)
        .padding(.bottom, 12)
        ScrollView {
        VStack(alignment: .leading, spacing: 18) {

            FanChart(fans: fans)
                .frame(height: 260)

            HStack(spacing: 14) {
                ForEach(fans) { fan in
                    let stats = store.stats(for: fan.id)
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 10) {
                            SpinningFan(rpm: fan.rpm, color: fan.color, size: 34)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(fan.name).font(.headline)
                                LiveNumber(id: fan.id, value: fan.rpm, style: .body, continuous: true) { formatter.string($0, unit: .rpm) }
                            }
                            Spacer()
                            Text("\(Int((fan.fraction * 100).rounded()))%")
                                .font(.title3.weight(.semibold)).monospacedDigit()
                                .foregroundStyle(fanLevelColor(fan.fraction))
                        }
                        FanGauge(fan: fan)
                        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 4) {
                            row(L10n.t(.fanRange), [fan.minRPM, fan.maxRPM].compactMap { $0 }
                                .map { formatter.string($0, unit: .rpm) }.joined(separator: " – "))
                            row(L10n.t(.minimum), stats.min.map { formatter.string($0, unit: .rpm) } ?? "–")
                            row(L10n.t(.maximum), stats.max.map { formatter.string($0, unit: .rpm) } ?? "–")
                            row(L10n.t(.average), stats.average.map { formatter.string($0, unit: .rpm) } ?? "–")
                        }
                        .font(.callout)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card()
                }
            }

            FanControlSection(fans: fans)
        }
        .padding([.horizontal, .bottom], 24)
        // Room for the chart's top "max" label inside the scroll view.
        .padding(.top, 14)
        }
        }
        .frame(minWidth: 680, idealWidth: 760, minHeight: 420, idealHeight: 900)
    }

    private func row(_ title: String, _ value: String) -> some View {
        GridRow {
            Text(title).foregroundStyle(.secondary)
            Text(value.isEmpty ? "–" : value).monospacedDigit()
        }
    }
}
