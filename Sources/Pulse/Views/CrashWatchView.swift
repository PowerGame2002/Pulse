import AppKit
import PulseCore
import SwiftUI

/// One entry of the crash list: a macOS report, an unexplained abrupt end of
/// a Pulse session, or both, plus the black box recorded before it.
struct Incident: Identifiable {
    enum Kind { case panic, crash, shutdown }

    let id: String
    let kind: Kind
    let date: Date
    let title: String
    let summary: String?
    let reportURL: URL?
    let blackBoxURL: URL?

    /// Matches reports with preserved black boxes. A panic is paired with a
    /// black box that ended at most ten minutes before it; a black box with no
    /// panic is an unexpected shutdown (power loss, forced power-off).
    static func build(reports: [DiagnosticReport], blackBoxes: [(end: Date, url: URL)]) -> [Incident] {
        var unused = blackBoxes
        var incidents: [Incident] = []
        for report in reports {
            var box: URL?
            if report.kind == .kernelPanic,
               let index = unused.firstIndex(where: { report.date.timeIntervalSince($0.end) >= -60
                   && report.date.timeIntervalSince($0.end) <= 600 }) {
                box = unused.remove(at: index).url
            }
            incidents.append(Incident(id: report.url.path, kind: report.kind == .kernelPanic ? .panic : .crash,
                                      date: report.date, title: report.process, summary: report.summary,
                                      reportURL: report.url, blackBoxURL: box))
        }
        for box in unused {
            incidents.append(Incident(id: box.url.path, kind: .shutdown, date: box.end, title: "",
                                      summary: nil, reportURL: nil, blackBoxURL: box.url))
        }
        return incidents.sorted { $0.date > $1.date }
    }
}

struct CrashWatchView: View {
    @Environment(AppModel.self) private var model
    @State private var incidents: [Incident] = []
    @State private var selection: Incident.ID?
    @State private var loading = true

    var body: some View {
        HSplitView {
            VStack(alignment: .leading, spacing: 0) {
                Text(L10n.t(.crashWatchIntro))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(14)
                Divider()
                if loading {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if incidents.isEmpty {
                    ContentUnavailableView(L10n.t(.noIncidents), systemImage: "checkmark.shield")
                } else {
                    List(incidents, selection: $selection) { incident in
                        IncidentRow(incident: incident)
                    }
                    .listStyle(.inset)
                }
            }
            .frame(minWidth: 300, idealWidth: 360)

            Group {
                if let incident = incidents.first(where: { $0.id == selection }) {
                    IncidentDetail(incident: incident)
                } else {
                    ContentUnavailableView(L10n.t(.crashWatch), systemImage: "heart.text.square")
                }
            }
            .frame(minWidth: 380, maxWidth: .infinity, maxHeight: .infinity)
        }
        .task { await reload() }
    }

    private func reload() async {
        loading = true
        let since = Date().addingTimeInterval(-30 * 86_400)
        let reports = await Task.detached(priority: .utility) {
            DiagnosticReportScanner.scan(since: since)
        }.value
        incidents = Incident.build(reports: reports, blackBoxes: model.blackBoxes)
        selection = incidents.first?.id
        loading = false
    }
}

private struct IncidentRow: View {
    let incident: Incident

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .foregroundStyle(color)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.callout.weight(.medium)).lineLimit(1)
                Text(incident.date, format: .dateTime.year().month().day().hour().minute())
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if incident.blackBoxURL != nil {
                Image(systemName: "waveform.path.ecg").foregroundStyle(.secondary).help("Sensor data available")
            }
        }
        .padding(.vertical, 3)
    }

    private var symbol: String {
        switch incident.kind {
        case .panic: "exclamationmark.octagon.fill"
        case .crash: "app.badge"
        case .shutdown: "power"
        }
    }

    private var color: Color {
        switch incident.kind {
        case .panic: .red
        case .crash: .orange
        case .shutdown: .yellow
        }
    }

    @MainActor private var title: String {
        switch incident.kind {
        case .panic: L10n.t(.kernelPanic)
        case .crash: "\(L10n.t(.appCrash)): \(incident.title)"
        case .shutdown: L10n.t(.unexpectedShutdown)
        }
    }
}

private struct IncidentDetail: View {
    @Environment(AppModel.self) private var model
    let incident: Incident
    @State private var summary: CauseAnalyzer.Summary?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(incident.kind == .crash ? incident.title : headline).font(.title2.weight(.semibold))
                    Text(incident.date, format: .dateTime.year().month().day().hour().minute().second())
                        .foregroundStyle(.secondary)
                    if let detail = incident.summary {
                        Text(detail).font(.callout.monospaced()).textSelection(.enabled)
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
                    }
                }

                if let summary {
                    if !summary.causes.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(L10n.t(.likelyCauses)).font(.headline)
                            ForEach(summary.causes, id: \.self) { cause in
                                Label(cause.label, systemImage: "arrow.right.circle.fill")
                                    .foregroundStyle(cause == .idle ? Color.secondary : Color.orange)
                            }
                        }
                    }
                    valuesTable(summary)
                } else if incident.kind != .crash {
                    Text(L10n.t(.noBlackBox)).foregroundStyle(.secondary)
                }

                HStack {
                    if let report = incident.reportURL {
                        Button(L10n.t(.openReport)) { NSWorkspace.shared.open(report) }
                        Button(L10n.t(.revealInFinder)) { NSWorkspace.shared.activateFileViewerSelecting([report]) }
                    }
                }
            }
            .padding(20)
        }
        .task(id: incident.id) { load() }
    }

    @MainActor private var headline: String {
        incident.kind == .panic ? L10n.t(.kernelPanic) : L10n.t(.unexpectedShutdown)
    }

    private func load() {
        guard let url = incident.blackBoxURL, let text = try? String(contentsOf: url, encoding: .utf8) else {
            summary = nil
            return
        }
        summary = CauseAnalyzer.analyze(BlackBoxFile.decode(text))
    }

    private func valuesTable(_ summary: CauseAnalyzer.Summary) -> some View {
        let formatter = model.settings.formatter
        return Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 6) {
            GridRow {
                Text("").gridColumnAlignment(.leading)
                Text(L10n.t(.lastValues)).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    .gridColumnAlignment(.trailing)
                Text(L10n.t(.peakValues)).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    .gridColumnAlignment(.trailing)
            }
            ForEach(BlackBoxChannel.allCases, id: \.self) { channel in
                if summary.last[channel] != nil || summary.peak[channel] != nil {
                    GridRow {
                        Text(channel.label)
                        Text(summary.last[channel].map { formatter.string($0, unit: channel.unit) } ?? "–")
                            .monospacedDigit()
                        Text(summary.peak[channel].map { formatter.string($0, unit: channel.unit) } ?? "–")
                            .monospacedDigit()
                    }
                }
            }
        }
        .padding(14)
        .card()
    }
}
