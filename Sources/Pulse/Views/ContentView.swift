import AppKit
import PulseCore
import SwiftUI

enum Page: String, CaseIterable, Identifiable {
    case overview, heatMap, sensors, processes, battery, crashWatch
    var id: String { rawValue }

    /// Pages that apply to this Mac (no battery page on a desktop).
    @MainActor static func available(hasBattery: Bool) -> [Page] {
        allCases.filter { $0 != .battery || hasBattery }
    }

    @MainActor var title: String {
        switch self {
        case .overview: L10n.t(.overview)
        case .heatMap: L10n.pick("Hőtérkép", "Heat Map")
        case .sensors: L10n.t(.sensors)
        case .processes: L10n.pick("Programok", "Processes")
        case .battery: L10n.pick("Akku-egészség", "Battery Health")
        case .crashWatch: L10n.t(.crashWatch)
        }
    }

    var symbol: String {
        switch self {
        case .overview: "square.grid.2x2"
        case .heatMap: "thermometer.sun"
        case .sensors: "list.bullet.indent"
        case .processes: "flame"
        case .battery: "battery.75percent"
        case .crashWatch: "heart.text.square"
        }
    }
}

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @SceneStorage("page") private var page: Page = .overview
    @State private var search = ""
    @State private var collapsedDevices: Set<String> = []

    var body: some View {
        // Keep the language in the view graph so switching re-renders at once.
        let _ = model.settings.language
        NavigationSplitView {
            List(selection: Binding(get: { Optional(page) }, set: { page = $0 ?? .overview })) {
                ForEach(Page.available(hasBattery: model.store.device(DeviceIDs.battery) != nil)) { page in
                    Label(page.title, systemImage: page.symbol).tag(page)
                }
                if !model.store.devices.isEmpty {
                    Section(SystemInfo.modelIdentifier) {
                        ForEach(model.store.devices.filter { $0.category != .system }) { device in
                            Button {
                                self.page = .sensors
                                collapsedDevices = Set(model.store.devices.map(\.id)).subtracting([device.id])
                            } label: {
                                Label(device.title, systemImage: device.category.symbol)
                                    .lineLimit(1)
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .safeAreaInset(edge: .bottom) { SidebarUpdateFooter() }
            .navigationSplitViewColumnWidth(min: 190, ideal: 220)
        } detail: {
            PageHost(page: page, search: $search, collapsedDevices: $collapsedDevices)
        }
        .searchable(text: $search, placement: .toolbar, prompt: L10n.t(.search))
        .onChange(of: search) { _, newValue in
            if !newValue.isEmpty && page != .sensors { page = .sensors }
        }
        .toolbar { toolbar }
        .overlay(alignment: .bottom) {
            if let toast = model.toast {
                ToastView(toast: toast)
                    .padding(.bottom, 20)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: model.toast)
        .frame(minWidth: 860, minHeight: 560)
        .onAppear {
            // Developer aid for --capture: `--page sensors` opens that page.
            let arguments = CommandLine.arguments
            if let index = arguments.firstIndex(of: "--page"), index + 1 < arguments.count,
               let requested = Page(rawValue: arguments[index + 1]) {
                page = requested
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup {
            Button {
                model.store.resetStatistics()
            } label: {
                Label(L10n.t(.resetStats), systemImage: "arrow.counterclockwise")
            }
            .help(L10n.t(.resetStats) + " (⌘R)")
            .keyboardShortcut("r", modifiers: .command)

            Button {
                model.toggleLogging()
            } label: {
                Label(model.isLogging ? L10n.t(.stopLogging) : L10n.t(.startLogging),
                      systemImage: model.isLogging ? "record.circle.fill" : "record.circle")
            }
            .foregroundStyle(model.isLogging ? Color.red : Color.primary)
            .help((model.isLogging ? L10n.t(.stopLogging) : L10n.t(.startLogging)) + " (⌘L)")
            .keyboardShortcut("l", modifiers: .command)

            Button {
                takeSnapshot()
            } label: {
                Label(L10n.t(.snapshot), systemImage: "camera")
            }
            .help(L10n.t(.snapshot) + " (⌘S)")
            .keyboardShortcut("s", modifiers: .command)
        }
    }

    private func takeSnapshot() {
        if SnapshotExporter.export(model: model, search: search) != nil {
            model.show(L10n.t(.snapshotSaved))
        } else {
            model.show(L10n.t(.snapshotFailed), isError: true)
        }
    }
}

/// The detail column. It alone reads the per-second timestamp, so the
/// split view, sidebar and toolbar are not rebuilt on every sample.
private struct PageHost: View {
    @Environment(AppModel.self) private var model
    let page: Page
    @Binding var search: String
    @Binding var collapsedDevices: Set<String>

    var body: some View {
        Group {
            switch page {
            case .overview: OverviewView()
            case .sensors: SensorsView(search: $search, collapsedDevices: $collapsedDevices)
            case .processes: ProcessesView()
            case .heatMap: HeatMapView()
            case .battery: BatteryHealthView()
            case .crashWatch: CrashWatchView()
            }
        }
        .navigationTitle(page.title)
        .navigationSubtitle(subtitle)
    }

    private var subtitle: String {
        guard let update = model.store.lastUpdate else { return "" }
        return update.formatted(date: .omitted, time: .standard)
    }
}

/// Bottom of the sidebar: the running version, which turns into a
/// "Check for updates" button on hover, and lights up by itself when a
/// newer release is out.
private struct SidebarUpdateFooter: View {
    @State private var updater = Updater.shared
    @State private var hovering = false
    @State private var justChecked = false

    var body: some View {
        Group {
            switch updater.state {
            case .available(let version):
                availableCard(version)
            case .downloading, .installing:
                progressRow
            default:
                versionRow
            }
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 10)
        .animation(.snappy, value: updater.state)
    }

    private var versionRow: some View {
        Button {
            justChecked = false
            Task {
                await updater.check(userInitiated: true, quiet: true)
                justChecked = true
                try? await Task.sleep(for: .seconds(4))
                justChecked = false
            }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: rowSymbol)
                    .foregroundStyle(rowColor)
                    .frame(width: 16)
                Text(rowText)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if updater.state == .checking { ProgressView().controlSize(.mini) }
            }
            .font(.callout)
            .foregroundStyle(hovering ? .primary : .secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(hovering ? Color.primary.opacity(0.07) : .clear,
                        in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(updater.state == .checking)
        .onHover { hovering = $0 }
        .help(L10n.pick("Frissítés keresése", "Check for updates"))
    }

    private var rowText: String {
        if updater.state == .checking { return L10n.pick("Keresés…", "Checking…") }
        if justChecked, updater.state == .upToDate { return L10n.pick("Ez a legfrissebb", "You're up to date") }
        if justChecked, case .failed = updater.state { return L10n.pick("Nem sikerült keresni", "Check failed") }
        if hovering { return L10n.pick("Frissítés keresése", "Check for updates") }
        return "Pulse \(Updater.currentVersion)"
    }

    private var rowSymbol: String {
        if justChecked, updater.state == .upToDate { return "checkmark.circle.fill" }
        if justChecked, case .failed = updater.state { return "exclamationmark.triangle.fill" }
        return hovering ? "arrow.triangle.2.circlepath" : "info.circle"
    }

    private var rowColor: Color {
        if justChecked, updater.state == .upToDate { return .green }
        if justChecked, case .failed = updater.state { return .orange }
        return .secondary
    }

    private func availableCard(_ version: String) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                Text(L10n.pick("Új verzió: \(version)", "New version: \(version)"))
                    .fontWeight(.semibold)
            }
            .font(.callout)
            Text(L10n.pick("Most: \(Updater.currentVersion)", "You have \(Updater.currentVersion)"))
                .font(.caption)
                .foregroundStyle(.secondary)
            Button {
                updater.installLatest()
            } label: {
                Label(L10n.pick("Frissítés", "Update"), systemImage: "arrow.down.circle.fill")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5)
                    .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(10)
        .background(Color.accentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color.accentColor.opacity(0.35)))
    }

    private var progressRow: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(updater.state == .installing
                 ? L10n.pick("Telepítés, újraindul…", "Installing, restarting…")
                 : L10n.pick("Letöltés…", "Downloading…"))
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
    }
}
