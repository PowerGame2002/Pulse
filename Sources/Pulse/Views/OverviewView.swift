import PulseCore
import SwiftUI

/// What a device card shows, derived from the latest readings.
@MainActor
struct CardSummary {
    let device: Device
    let temperature: Reading?
    let primary: Reading?
    let secondary: [Reading]
    let chartMetric: Reading?
    let metricOptions: [Reading]

    init(device: Device, store: SensorStore, preferredMetric: String?) {
        self.device = device
        let readings = store.readings(of: device.id)
        let topLevel = readings.filter { $0.parentID == nil }

        let summaryTemperatureKeys = ["cores", "pcores", "gpusensors"]
        temperature = summaryTemperatureKeys.lazy.compactMap { store.reading("\(device.id)/\($0)") }.first
            ?? topLevel.filter { $0.kind == .temperature }.max { $0.value < $1.value }

        let primaryKeys = ["load.total", "load", "charge", "down", "read"]
        let primary = primaryKeys.lazy.compactMap { store.reading("\(device.id)/\($0)") }.first
            ?? topLevel.first { $0.kind == .fan }
        self.primary = primary

        var secondary: [Reading] = []
        let preferredKinds: [SensorKind] = [.power, .fan, .memory, .throughput, .storage, .battery]
        for kind in preferredKinds {
            for reading in topLevel where reading.kind == kind && reading.id != primary?.id {
                guard secondary.count < 3 else { break }
                if secondary.contains(where: { $0.kind == kind && kind != .throughput }) { continue }
                secondary.append(reading)
            }
        }
        self.secondary = secondary

        let chartable: Set<SensorKind> = [.temperature, .load, .power, .fan, .throughput, .battery]
        let options = topLevel.filter { chartable.contains($0.kind) && $0.unit != .count && $0.unit != .milliampHours }
        metricOptions = options
        let fallbackTemperature = temperature
        chartMetric = preferredMetric.flatMap { id in options.first { $0.id == id } }
            ?? primary ?? fallbackTemperature ?? options.first
    }
}

struct OverviewView: View {
    @Environment(AppModel.self) private var model
    @State private var selectedDevice: Device?

    private let columns = [GridItem(.adaptive(minimum: 280, maximum: 520), spacing: 16)]

    var body: some View {
        let store = model.store
        ScrollViewReader { scroller in
        ScrollView {
            if store.devices.isEmpty {
                ProgressView(L10n.t(.waitingForData))
                    .frame(maxWidth: .infinity, minHeight: 300)
            } else {
                LazyVGrid(columns: columns, spacing: 16) {
                    ForEach(cardDevices(store)) { device in
                        Group {
                            if device.category == .fans {
                                FanCard(device: device)
                            } else {
                                DeviceCard(summary: CardSummary(device: device, store: store,
                                                                preferredMetric: model.settings.cardMetrics[device.id]))
                            }
                        }
                        .onTapGesture { selectedDevice = device }
                        .id(device.id)
                    }
                }
                .padding(20)
                .task {
                    // Developer aid for --capture: `--open-device fans` opens that detail.
                    let arguments = ProcessInfo.processInfo.arguments
                    if let index = arguments.firstIndex(of: "--open-device"), index + 1 < arguments.count {
                        try? await Task.sleep(for: .seconds(1))
                        selectedDevice = store.devices.first { $0.id == arguments[index + 1] }
                    }
                    if let index = arguments.firstIndex(of: "--scroll-to"), index + 1 < arguments.count {
                        try? await Task.sleep(for: .seconds(1))
                        scroller.scrollTo(arguments[index + 1], anchor: .bottom)
                    }
                }
            }
        }
        .sheet(item: $selectedDevice) { device in
            Group {
                if device.category == .fans {
                    FanDetailView(deviceID: device.id)
                } else {
                    DeviceDetailView(deviceID: device.id)
                }
            }
            .environment(model)
        }
        }
    }

    /// Cards in a fixed, sensible order; system and secondary drives stay in
    /// the sensor list.
    private func cardDevices(_ store: SensorStore) -> [Device] {
        store.devices.filter { device in
            switch device.category {
            case .system: return false
            case .storage: return device.id == DeviceIDs.storage
            case .volume: return device.id == "volume.root"
            default: return true
            }
        }
    }
}

struct DeviceCard: View {
    @Environment(AppModel.self) private var model
    let summary: CardSummary

    var body: some View {
        let settings = model.settings
        let formatter = settings.formatter
        let accent = Palette.accent(for: summary.device.category)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: summary.device.category.symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(accent)
                    .frame(width: 30, height: 30)
                    .background(accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(summary.device.title)
                        .font(.headline)
                        .lineLimit(1)
                    if let detail = summary.device.subtitle {
                        Text(detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                if let temperature = summary.temperature {
                    HeatTile(text: formatter.compact(temperature.value, unit: .celsius),
                             level: settings.thresholds.level(for: temperature.value, unit: .celsius,
                                                              kind: .temperature))
                }
            }

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if let primary = summary.primary {
                    Text(formatter.string(primary.value, unit: primary.unit))
                        .font(.system(size: 30, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text(primary.title)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else {
                    Text(L10n.t(.noData)).foregroundStyle(.secondary)
                }
            }

            if let metric = summary.chartMetric {
                VStack(alignment: .leading, spacing: 4) {
                    Sparkline(points: model.store.history(for: metric.id, last: 310),
                              color: accent, domain: metric.unit == .percent ? 0...100 : nil, window: 300)
                        .frame(height: 54)
                    if metric.id != summary.primary?.id {
                        Text("\(metric.title) · \(formatter.string(metric.value, unit: metric.unit))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if !summary.secondary.isEmpty {
                HStack(spacing: 14) {
                    ForEach(summary.secondary) { reading in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(reading.title)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            Text(formatter.string(reading.value, unit: reading.unit))
                                .font(.callout.weight(.medium))
                                .monospacedDigit()
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(16)
        .frame(minHeight: 214, alignment: .top)
        .card()
        .contentShape(RoundedRectangle(cornerRadius: 14))
        .help(summary.device.title)
    }
}
