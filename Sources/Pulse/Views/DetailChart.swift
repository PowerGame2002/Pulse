import Charts
import PulseCore
import SwiftUI

/// Large history chart with hover read-out and Now/Min/Max/Avg figures.
struct DetailChart: View {
    @Environment(AppModel.self) private var model
    let readingID: String
    var color: Color = .accentColor

    @State private var hover: HistoryPoint?
    @Environment(\.sampleInterval) private var interval

    var body: some View {
        let store = model.store
        let formatter = model.settings.formatter
        let reading = store.reading(readingID)
        // Five minutes: long enough for a trend, short enough to watch the
        // line move.
        let window: TimeInterval = 300
        let points = store.history(for: readingID, last: window + interval)
        let unit = reading?.unit ?? .count
        let stats = store.stats(for: readingID)
        let rawDomain = domain(points, unit)
        let shownDomain = formatter.displayValue(rawDomain.lowerBound, unit: unit)...formatter.displayValue(rawDomain.upperBound, unit: unit)
        let end = points.last?.time ?? Date()

        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(reading?.title ?? readingID).font(.title3.weight(.semibold))
                    Text(L10n.pick("utolsó 5 perc", "last 5 minutes")).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                figure(L10n.t(.now), reading.map { formatter.string($0.value, unit: unit) })
                figure(L10n.t(.minimum), stats.min.map { formatter.string($0, unit: unit) })
                figure(L10n.t(.maximum), stats.max.map { formatter.string($0, unit: unit) })
                figure(L10n.t(.average), stats.average.map { formatter.string($0, unit: unit) })
            }

            // Swift Charts draws the axes, grid and hover read-out; the line
            // itself is the frame-by-frame sparkline layer in the plot area,
            // so it draws continuously instead of jumping once a second.
            Chart {
                if let hover {
                    RuleMark(x: .value("Time", hover.time))
                        .foregroundStyle(.secondary.opacity(0.5))
                        .annotation(position: .top, overflowResolution: .init(x: .fit, y: .disabled)) {
                            VStack(spacing: 2) {
                                Text(formatter.string(hover.value, unit: unit)).font(.callout.weight(.semibold))
                                Text(hover.time, format: .dateTime.hour().minute().second())
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                            .padding(6)
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
                        }
                    PointMark(x: .value("Time", hover.time),
                              y: .value("Value", formatter.displayValue(hover.value, unit: unit)))
                        .foregroundStyle(color)
                }
            }
            .chartYScale(domain: shownDomain)
            .chartXScale(domain: end.addingTimeInterval(-window)...end)
            .chartBackground { proxy in
                GeometryReader { geometry in
                    if let plot = proxy.plotFrame.map({ geometry[$0] }) {
                        Sparkline(points: points, color: color, domain: rawDomain, window: window)
                            .frame(width: plot.width, height: plot.height)
                            .offset(x: plot.minX, y: plot.minY)
                    }
                }
            }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 6)) { _ in
                    AxisGridLine().foregroundStyle(.quaternary)
                    AxisValueLabel(format: .dateTime.hour().minute())
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading) { value in
                    AxisGridLine().foregroundStyle(.quaternary)
                    AxisValueLabel {
                        if let number = value.as(Double.self) {
                            Text(axisLabel(number, unit: unit, formatter: formatter))
                        }
                    }
                }
            }
            .chartOverlay { proxy in
                GeometryReader { geometry in
                    Rectangle().fill(.clear).contentShape(Rectangle())
                        .onContinuousHover { phase in
                            switch phase {
                            case .active(let location):
                                guard let frame = proxy.plotFrame.map({ geometry[$0] }),
                                      let date: Date = proxy.value(atX: location.x - frame.origin.x) else { return }
                                hover = points.min { abs($0.time.timeIntervalSince(date)) < abs($1.time.timeIntervalSince(date)) }
                            case .ended:
                                hover = nil
                            }
                        }
                }
            }
        }
    }

    private func figure(_ title: String, _ value: String?) -> some View {
        VStack(alignment: .trailing, spacing: 1) {
            Text(title).font(.caption2).foregroundStyle(.secondary)
            Text(value ?? "–").font(.callout.weight(.medium)).monospacedDigit()
        }
        .frame(minWidth: 64, alignment: .trailing)
    }

    private func domain(_ points: [HistoryPoint], _ unit: SensorUnit) -> ClosedRange<Double> {
        if unit == .percent { return 0...100 }
        let formatter = model.settings.formatter
        let values = points.map { formatter.displayValue($0.value, unit: unit) }
        let low = values.min() ?? 0
        let high = values.max() ?? 1
        let padding = max((high - low) * 0.15, unit == .celsius ? 2 : 0.5)
        return max(0, low - padding)...(high + padding)
    }

    /// Axis labels without decimals for temperatures, with units for bytes.
    private func axisLabel(_ value: Double, unit: SensorUnit, formatter: ValueFormatter) -> String {
        switch unit {
        case .celsius: return "\(Int(value.rounded()))°"
        case .percent: return "\(Int(value.rounded()))%"
        case .bytes, .bytesPerSecond: return formatter.string(value, unit: unit)
        default: return value >= 100 ? "\(Int(value.rounded()))" : String(format: "%.1f", value)
        }
    }
}

/// Sheet opened from an overview card: big chart plus all device values.
struct DeviceDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let deviceID: String

    var body: some View {
        let store = model.store
        let settings = model.settings
        if let device = store.device(deviceID) {
            let summary = CardSummary(device: device, store: store, preferredMetric: settings.cardMetrics[deviceID])
            let accent = Palette.accent(for: device.category)
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Label(device.title, systemImage: device.category.symbol)
                        .font(.title2.weight(.semibold))
                    Spacer()
                    Button(L10n.t(.close)) { dismiss() }
                        .keyboardShortcut(.cancelAction)
                }
                if let metric = summary.chartMetric {
                    DetailChart(readingID: metric.id, color: accent)
                        .frame(height: 260)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(summary.metricOptions) { option in
                            let selected = option.id == summary.chartMetric?.id
                            Button {
                                settings.cardMetrics[deviceID] = option.id
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(option.title).font(.caption).lineLimit(1)
                                    Text(settings.formatter.string(option.value, unit: option.unit))
                                        .font(.callout.weight(.semibold)).monospacedDigit()
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(selected ? accent.opacity(0.2) : Color.primary.opacity(0.05),
                                            in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(selected ? accent : .clear, lineWidth: 1.5))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(24)
            .frame(minWidth: 680, minHeight: 440)
        } else {
            Text(L10n.t(.noData)).padding(40)
        }
    }
}
