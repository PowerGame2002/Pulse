import AppKit
import PulseCore
import SwiftUI

/// The coloured tiles shown in the menu bar, as a SwiftUI view: a tiny
/// caption on top says what each value is (CPU, GPU, RAM, fan), the value
/// sits under it, and the tile colour follows how hot or busy it is.
struct MenuBarLabelContent: View {
    let store: SensorStore
    let settings: AppSettings

    var body: some View {
        let readings = settings.menuBarSensors.compactMap { store.reading($0) }
        HStack(spacing: 3) {
            if readings.isEmpty {
                Image(systemName: "waveform.path.ecg").font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
            }
            ForEach(readings) { reading in
                tile(for: reading)
            }
        }
        .fixedSize()
    }

    private func tile(for reading: Reading) -> some View {
        VStack(spacing: -1) {
            HStack(spacing: 2) {
                Image(systemName: symbol(for: reading))
                Text(caption(for: reading))
            }
            .font(.system(size: 7, weight: .heavy))
            .opacity(0.85)
            Text(value(for: reading))
                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                .monospacedDigit()
        }
        .foregroundStyle(.white)
        .fixedSize()
        .padding(.horizontal, 5)
        .frame(height: 21)
        .background(color(for: reading).gradient, in: RoundedRectangle(cornerRadius: 4.5))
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
            return Color(red: 0.20, green: 0.50, blue: 0.80)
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

    @MainActor private func render() -> NSImage? {
        let renderer = ImageRenderer(content: MenuBarLabelContent(store: model.store, settings: model.settings))
        renderer.scale = NSScreen.main?.backingScaleFactor ?? 2
        guard let image = renderer.nsImage else { return nil }
        image.isTemplate = false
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
