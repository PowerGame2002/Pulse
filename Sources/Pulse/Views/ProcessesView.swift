import AppKit
import PulseCore
import SwiftUI

/// Samples per-program usage while the Processes page is on screen.
@MainActor
@Observable
final class ProcessModel {
    enum Sort: String, CaseIterable, Identifiable {
        case cpu, memory, wakeups
        var id: String { rawValue }
    }

    private(set) var usages: [ProcessMonitor.Usage] = []
    private(set) var totalCPU = 0.0
    var sort: Sort = .cpu

    private let monitor = ProcessMonitor()
    private var task: Task<Void, Never>?

    var sorted: [ProcessMonitor.Usage] {
        let key: (ProcessMonitor.Usage) -> Double = switch sort {
        case .cpu: \.cpu
        case .memory: \.memory
        case .wakeups: \.wakeups
        }
        return usages.sorted { key($0) > key($1) }
    }

    func start() {
        guard task == nil else { return }
        task = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let monitor = self.monitor
                let result = await Task.detached(priority: .utility) { monitor.sample() }.value
                self.usages = result
                self.totalCPU = result.reduce(0) { $0 + $1.cpu }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
    }

    /// Asks the program to quit (apps through AppKit, so they can save).
    func quit(_ usage: ProcessMonitor.Usage, force: Bool) {
        for pid in usage.pids {
            if let app = NSRunningApplication(processIdentifier: pid) {
                if force { app.forceTerminate() } else { app.terminate() }
            } else {
                kill(pid, force ? SIGKILL : SIGTERM)
            }
        }
    }
}

extension ProcessMonitor: @unchecked Sendable {}

struct ProcessesView: View {
    @Environment(AppModel.self) private var app
    @State private var model = ProcessModel()
    @State private var pendingQuit: ProcessMonitor.Usage?
    @State private var hovered: String?

    private let ownPID = ProcessInfo.processInfo.processIdentifier

    var body: some View {
        let formatter = app.settings.formatter
        let rows = Array(model.sorted.prefix(30))
        let cores = Double(SystemInfo.logicalCores)

        VStack(alignment: .leading, spacing: 0) {
            header(cores: cores)
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
            Divider()
            if rows.isEmpty {
                ProgressView(L10n.t(.waitingForData))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                columnHeader
                    .padding(.horizontal, 22)
                    .padding(.top, 10)
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(Array(rows.enumerated()), id: \.element.id) { index, usage in
                            row(usage, rank: index + 1, cores: cores, formatter: formatter)
                        }
                    }
                    .padding(12)
                }
            }
            Divider()
            Text(L10n.pick("Csak a te programjaid látszanak; a rendszer saját folyamataihoz rendszergazdai jog kell.",
                           "Only your own programs are listed; system processes need administrator rights."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
        }
        .onAppear { model.start() }
        .onDisappear { model.stop() }
        .confirmationDialog(quitTitle, isPresented: Binding(get: { pendingQuit != nil },
                                                             set: { if !$0 { pendingQuit = nil } }),
                            presenting: pendingQuit) { usage in
            Button(L10n.pick("Kilépés", "Quit")) { model.quit(usage, force: false) }
            Button(L10n.pick("Kényszerített kilépés", "Force Quit"), role: .destructive) {
                model.quit(usage, force: true)
            }
            Button(L10n.pick("Mégse", "Cancel"), role: .cancel) {}
        } message: { _ in
            Text(L10n.pick("A nem mentett munka elveszhet.", "Unsaved work may be lost."))
        }
    }

    /// Labels above the value columns, aligned with the row layout.
    private var columnHeader: some View {
        HStack(spacing: 12) {
            Text(L10n.pick("Program", "Program"))
            Spacer()
            Text("CPU").frame(width: 72, alignment: .trailing)
            Text(L10n.pick("Memória", "Memory")).frame(width: 84, alignment: .trailing)
            Color.clear.frame(width: 22, height: 1)
        }
        .font(.caption.weight(.medium))
        .foregroundStyle(.secondary)
        .padding(.leading, 32)
    }

    private var quitTitle: String {
        guard let pendingQuit else { return "" }
        return L10n.pick("Kilépsz ebből: \(pendingQuit.name)?", "Quit \(pendingQuit.name)?")
    }

    private func header(cores: Double) -> some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(L10n.pick("Mi terheli most a gépet?", "What is using the Mac right now?"))
                    .font(.title3.weight(.semibold))
                Text(L10n.pick("Programonként összesítve, 2 másodpercenként frissül. 100% = egy teljes processzorszál.",
                               "Per program, updated every 2 seconds. 100% = one full CPU thread."))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Picker("", selection: $model.sort) {
                Text("CPU").tag(ProcessModel.Sort.cpu)
                Text(L10n.pick("Memória", "Memory")).tag(ProcessModel.Sort.memory)
                Text(L10n.pick("Ébresztések", "Wakeups")).tag(ProcessModel.Sort.wakeups)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .help(L10n.pick("Rendezés", "Sort by"))
        }
    }

    private func row(_ usage: ProcessMonitor.Usage, rank: Int, cores: Double, formatter: ValueFormatter) -> some View {
        let share = min(1, usage.cpu / (cores * 100))
        let isSelf = usage.pids.contains(ownPID)
        return HStack(spacing: 12) {
            Text("\(rank)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.tertiary)
                .frame(width: 20, alignment: .trailing)
            AppIcon(usage: usage)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(usage.name).font(.body.weight(.medium)).lineLimit(1)
                    if usage.pids.count > 1 {
                        Text(L10n.pick("\(usage.pids.count) folyamat", "\(usage.pids.count) processes"))
                            .font(.caption2)
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(.quaternary, in: Capsule())
                            .foregroundStyle(.secondary)
                    }
                }
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.07))
                        Capsule().fill(cpuColor(usage.cpu).gradient)
                            .frame(width: max(3, geometry.size.width * share))
                    }
                }
                .frame(height: 5)
                .animation(.smooth(duration: 0.5), value: share)
            }
            Text(String(format: "%.1f%%", usage.cpu))
                .font(.body.weight(.semibold).monospacedDigit())
                .foregroundStyle(cpuColor(usage.cpu))
                .frame(width: 72, alignment: .trailing)
            Text(formatter.string(usage.memory, unit: .bytes))
                .font(.body.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 84, alignment: .trailing)
            Button {
                pendingQuit = usage
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .opacity(hovered == usage.id && !isSelf ? 1 : 0)
            .disabled(isSelf)
            .help(L10n.pick("Program bezárása", "Quit program"))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(hovered == usage.id ? Color.primary.opacity(0.05) : .clear,
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .contentShape(Rectangle())
        .onHover { inside in hovered = inside ? usage.id : (hovered == usage.id ? nil : hovered) }
        .contextMenu {
            if let bundle = usage.bundlePath {
                Button(L10n.pick("Megjelenítés a Finderben", "Show in Finder")) {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: bundle)])
                }
            }
            if !isSelf {
                Button(L10n.pick("Kilépés…", "Quit…")) { pendingQuit = usage }
            }
        }
    }

    private func cpuColor(_ cpu: Double) -> Color {
        switch cpu {
        case ..<25: HeatLevel.cool.color
        case ..<60: HeatLevel.normal.color
        case ..<100: HeatLevel.warm.color
        default: HeatLevel.hot.color
        }
    }
}

/// The program's own icon (apps) or a generic executable icon.
private struct AppIcon: View {
    let usage: ProcessMonitor.Usage

    var body: some View {
        Image(nsImage: icon)
            .resizable()
            .interpolation(.high)
            .frame(width: 26, height: 26)
    }

    /// Icons are looked up once per program: the rows are rebuilt every
    /// refresh, and NSWorkspace icon lookups are not cheap.
    @MainActor private static var cache: [String: NSImage] = [:]

    private var icon: NSImage {
        let key = usage.bundlePath ?? usage.name
        if let cached = Self.cache[key] { return cached }
        let image: NSImage
        if let bundle = usage.bundlePath {
            image = NSWorkspace.shared.icon(forFile: bundle)
        } else if let pid = usage.pids.first, let app = NSRunningApplication(processIdentifier: pid)?.icon {
            image = app
        } else {
            image = NSWorkspace.shared.icon(for: .unixExecutable)
        }
        if Self.cache.count > 400 { Self.cache.removeAll() }
        Self.cache[key] = image
        return image
    }
}
