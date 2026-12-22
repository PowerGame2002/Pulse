import AppKit
import PulseCore
import SwiftUI

/// The coloured tiles shown in the menu bar, as a SwiftUI view: a tiny
/// caption on top says what each value is (CPU, GPU, RAM, fan), the value
/// sits under it, and the tile colour follows how hot or busy it is.
struct MenuBarLabelContent: View {
    let store: SensorStore
    let settings: AppSettings
    /// Light or dark menu bar: the tiles have no background of their own.
    var dark = true

    private var ink: Color { dark ? .white : .black }

    var body: some View {
        let readings = settings.menuBarSensors.compactMap { store.reading($0) }
        HStack(spacing: 7) {
            if readings.isEmpty {
                Image(systemName: "waveform.path.ecg").font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(ink)
            }
            ForEach(readings) { reading in
                tile(for: reading)
            }
        }
        .fixedSize()
    }

    /// Everything the rendered tiles depend on: when it has not changed the
    /// label reuses the last image instead of rendering a new one.
    var signature: String {
        let readings = settings.menuBarSensors.compactMap { store.reading($0) }
        return "\(dark);" + readings.map {
            "\($0.id)=\(value(for: $0))|\(caption(for: $0))|\(color(for: $0))|\(Int(fill(for: $0) * 40))"
        }.joined(separator: ";")
    }

    /// A caption, the value, and a slim bar underneath showing how close the
    /// value is to the top of its range, coloured by its level.
    private func tile(for reading: Reading) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(caption(for: reading))
                .font(.system(size: 7.5, weight: .bold))
                .foregroundStyle(ink.opacity(0.55))
            Text(value(for: reading))
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(ink)
        }
        .fixedSize()
        .padding(.bottom, 4.5)
        .overlay(alignment: .bottomLeading) {
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(ink.opacity(0.15))
                    Capsule().fill(color(for: reading))
                        .frame(width: max(2.5, geometry.size.width * fill(for: reading)))
                }
            }
            .frame(height: 2.5)
        }
        .frame(minWidth: 34, alignment: .leading)
        .padding(.horizontal, 3)
        .frame(height: 21)
    }

    /// 0...1: how far the value is along its range.
    private func fill(for reading: Reading) -> Double {
        let fraction: Double
        switch reading.kind {
        case .fan:
            let low = store.reading(reading.id + ".min")?.value ?? 0
            let high = store.reading(reading.id + ".max")?.value ?? 6000
            fraction = high > low ? (reading.value - low) / (high - low) : 0
        case .memory:
            fraction = (store.reading("\(reading.deviceID)/load")?.value ?? 0) / 100
        case .temperature:
            // 30 °C reads as empty, 100 °C as full.
            fraction = (reading.value - 30) / 70
        case .load:
            fraction = reading.value / 100
        default:
            fraction = 0.5
        }
        return min(1, max(0, fraction))
    }

    // MARK: Content

    private func category(of reading: Reading) -> DeviceCategory? {
        store.device(reading.deviceID)?.category
    }

    private func caption(for reading: Reading) -> String {
        switch reading.kind {
        case .fan:
            return L10n.pick("VENTI", "FAN")
        case .memory:
            return "RAM"
        default:
            switch category(of: reading) {
            case .cpu: return "CPU"
            case .gpu: return "GPU"
            case .memory: return "RAM"
            case .battery: return L10n.pick("AKKU", "BATT")
            case .storage: return "SSD"
            default: return reading.kind == .temperature ? L10n.pick("HŐ", "TEMP") : String(reading.title.prefix(5)).uppercased()
            }
        }
    }

    private func symbol(for reading: Reading) -> String {
        switch reading.kind {
        case .temperature: "thermometer.medium"
        case .load: "gauge.with.dots.needle.33percent"
        case .fan: "fan.fill"
        case .memory: "memorychip"
        case .power: "bolt.fill"
        default: "circle.fill"
        }
    }

    private func value(for reading: Reading) -> String {
        switch reading.kind {
        case .fan: "\(Int(reading.value.rounded()))"
        default: settings.formatter.compact(reading.value, unit: reading.unit)
        }
    }

    private func color(for reading: Reading) -> Color {
        switch reading.kind {
        case .fan:
            return Color(red: 0.35, green: 0.70, blue: 0.98)
        case .memory:
            // Memory in bytes takes its colour from how full memory is.
            guard let load = store.reading("\(reading.deviceID)/load") else { return Color(white: 0.35) }
            return settings.thresholds.level(for: load.value, unit: load.unit, kind: load.kind).color
        case .temperature, .load:
            return settings.thresholds.level(for: reading.value, unit: reading.unit, kind: reading.kind).color
        default:
            return Color(white: 0.35)
        }
    }
}

/// Menu bar labels cannot draw backgrounds, so the tiles are rendered to an
/// image first.
struct MenuBarLabel: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        // Reading `generation` makes the label refresh with every sample.
        let _ = model.store.generation
        Group {
            if let image = render() {
                Image(nsImage: image)
            } else {
                Image(systemName: "waveform.path.ecg")
            }
        }
        .task { openMainWindowAtLaunch() }
        .onReceive(DistributedNotificationCenter.default().publisher(for: SingleInstance.showWindowNotification)) { _ in
            // A second launch handed off to this copy: show the window.
            NSApp.setActivationPolicy(.regular)
            openWindow(id: "main")
            NSApp.activate()
        }
    }

    /// The menu bar label exists from launch to quit, so it is the one place
    /// that can open the main window when macOS restored it as closed.
    @MainActor private func openMainWindowAtLaunch() {
        guard !model.didOpenWindowAtLaunch else { return }
        model.didOpenWindowAtLaunch = true
        let hasWindow = NSApp.windows.contains { $0.isVisible && $0.level == .normal && $0.frame.width > 400 }
        if !hasWindow {
            openWindow(id: "main")
            NSApp.activate()
        }
    }

    @MainActor private static var lastSignature = ""
    @MainActor private static var lastImage: NSImage?

    @MainActor private func render() -> NSImage? {
        let dark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let content = MenuBarLabelContent(store: model.store, settings: model.settings, dark: dark)
        let signature = content.signature + "#\(NSScreen.main?.backingScaleFactor ?? 2)"
        if signature == Self.lastSignature, let image = Self.lastImage { return image }
        let renderer = ImageRenderer(content: content)
        renderer.scale = NSScreen.main?.backingScaleFactor ?? 2
        guard let image = renderer.nsImage else { return nil }
        image.isTemplate = false
        Self.lastSignature = signature
        Self.lastImage = image
        // Developer aid: `--menubar-png <path>` saves the label for checking.
        let arguments = CommandLine.arguments
        if let index = arguments.firstIndex(of: "--menubar-png"), index + 1 < arguments.count,
           let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff) {
            try? bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: arguments[index + 1]))
        }
        return image
    }
}

/// The window that drops down from the menu bar item.
struct MenuBarPanel: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @State private var control = FanControlModel()

    var body: some View {
        let store = model.store
        let formatter = model.settings.formatter
        VStack(alignment: .leading, spacing: 10) {
            ForEach(panelDevices(store)) { device in
                let summary = CardSummary(device: device, store: store,
                                          preferredMetric: model.settings.cardMetrics[device.id])
                HStack(spacing: 10) {
                    Image(systemName: device.category.symbol)
                        .foregroundStyle(Palette.accent(for: device.category))
                        .frame(width: 20)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(device.title).font(.callout.weight(.medium)).lineLimit(1)
                        Text(SensorTree.headline(for: device, store: store, formatter: formatter))
                            .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    if let metric = summary.chartMetric {
                        Sparkline(points: store.history(for: metric.id, last: 130),
                                  color: Palette.accent(for: device.category),
                                  domain: metric.unit == .percent ? 0...100 : nil, window: 120)
                            .frame(width: 70, height: 22)
                    }
                }
            }
            if control.installed {
                Divider()
                VStack(alignment: .leading, spacing: 6) {
                    Text(L10n.pick("Ventilátor-profil", "Fan profile") + ": " + control.activeProfile.title)
                        .font(.caption).foregroundStyle(.secondary)
                    HStack(spacing: 6) {
                        ForEach(FanControlConfig.Profile.allCases.filter { $0 != .custom }, id: \.self) { profile in
                            Button {
                                control.setProfile(profile)
                            } label: {
                                Image(systemName: profile.symbol)
                                    .frame(maxWidth: .infinity, minHeight: 22)
                            }
                            .buttonStyle(.bordered)
                            .tint(control.activeProfile == profile ? .accentColor : nil)
                            .help(profile.explanation)
                        }
                    }
                }
            }
            Divider()
            HStack {
                Button(L10n.t(.openPulse)) {
                    NSApp.setActivationPolicy(.regular)
                    openWindow(id: "main")
                    NSApp.activate()
                }
                Spacer()
                Button(L10n.t(.quit)) { NSApp.terminate(nil) }
            }
        }
        .padding(14)
        .frame(width: 320)
        .task {
            control.load()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                control.refresh()
            }
        }
    }

    private func panelDevices(_ store: SensorStore) -> [Device] {
        store.devices.filter { [.cpu, .gpu, .memory, .battery, .fans].contains($0.category) }
    }
}
