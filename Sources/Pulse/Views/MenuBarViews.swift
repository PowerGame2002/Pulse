import AppKit
import PulseCore
import SwiftUI

/// The coloured tiles shown in the menu bar, as a SwiftUI view.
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
                let level = settings.thresholds.level(for: reading.value, unit: reading.unit, kind: reading.kind)
                HStack(spacing: 2) {
                    if reading.kind == .fan {
                        Image(systemName: "fan.fill").font(.system(size: 9, weight: .bold))
                    }
                    Text(reading.kind == .fan ? Self.thousands(reading.value)
                                              : settings.formatter.compact(reading.value, unit: reading.unit))
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .monospacedDigit()
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 4)
                .frame(height: 16)
                .background(tileColor(reading, level).gradient, in: RoundedRectangle(cornerRadius: 4))
            }
        }
    }

    /// 2430 RPM → "2.4k": short enough for the menu bar.
    static func thousands(_ rpm: Double) -> String {
        rpm >= 1000 ? String(format: "%.1fk", rpm / 1000) : String(Int(rpm.rounded()))
    }

    private func tileColor(_ reading: Reading, _ level: HeatLevel) -> Color {
        switch reading.kind {
        case .fan: Color(red: 0.20, green: 0.50, blue: 0.80)
        case .temperature, .load: level.color
        default: Color(white: 0.35)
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
