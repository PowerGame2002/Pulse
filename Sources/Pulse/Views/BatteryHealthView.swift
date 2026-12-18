import PulseCore
import SwiftUI

/// Battery health at a glance: how much capacity is left, how worn the
/// cells are, and a plain answer to "should I replace it?".
struct BatteryHealthView: View {
    @Environment(AppModel.self) private var model
    @State private var report: BatteryReport?

    private let columns = [GridItem(.adaptive(minimum: 250, maximum: 420), spacing: 16)]

    var body: some View {
        ScrollView {
            if let report {
                VStack(alignment: .leading, spacing: 16) {
                    verdictBanner(report)
                    LazyVGrid(columns: columns, spacing: 16) {
                        capacityCard(report)
                        cyclesCard(report)
                        if !report.cellVoltages.isEmpty { cellsCard(report) }
                        powerCard(report)
                        detailsCard(report)
                    }
                }
                .padding(20)
            } else {
                ProgressView(L10n.t(.waitingForData))
                    .frame(maxWidth: .infinity, minHeight: 300)
            }
        }
        .task {
            // The report is cheap but rarely changes: refresh every 10 s.
            while !Task.isCancelled {
                report = await Task.detached(priority: .utility) { BatteryReport.current() }.value
                try? await Task.sleep(for: .seconds(10))
            }
        }
    }

    // MARK: Verdict

    private func verdictBanner(_ report: BatteryReport) -> some View {
        let (title, message, color, symbol) = verdictText(report)
        return HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 44, height: 44)
                .background(color.opacity(0.15), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.title3.weight(.semibold))
                Text(message).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
        }
        .padding(16)
        .card()
    }

    private func verdictText(_ report: BatteryReport) -> (String, String, Color, String) {
        let health = report.healthPercent.map { Int($0.rounded()) }
        switch report.verdict {
        case .good:
            return (L10n.pick("Az akku jó állapotban van", "The battery is in good shape"),
                    L10n.pick("A kapacitás nagy része megvan, nincs teendő.",
                              "Most of the capacity is still there; nothing to do."),
                    HeatLevel.cool.color, "checkmark.seal.fill")
        case .aging:
            return (L10n.pick("Az akku öregszik", "The battery is aging"),
                    L10n.pick("Még használható, de érezhetően rövidebb ideig bírja, mint újkorában\(health.map { " (\($0)%)" } ?? "").",
                              "Still usable, but it lasts noticeably less than when new\(health.map { " (\($0)%)" } ?? "")."),
                    HeatLevel.warm.color, "exclamationmark.triangle.fill")
        case .replace:
            return (L10n.pick("Akkucsere javasolt", "Battery replacement recommended"),
                    L10n.pick("Az akku már csak a gyári kapacitás \(health.map { "\($0)%-át" } ?? "kis részét") tudja, és a macOS is szervizt javasol. Töltőről használva a gép rendben működik, de akkuról csak rövid ideig bírja. Egy csere visszaadja az eredeti üzemidőt.",
                              "The battery holds only \(health.map { "\($0)%" } ?? "a fraction") of its design capacity and macOS recommends service. On the charger the Mac works fine, on battery it lasts only a short time. A replacement restores the original runtime."),
                    HeatLevel.hot.color, "battery.0percent")
        }
    }

    // MARK: Cards

    private func capacityCard(_ report: BatteryReport) -> some View {
        let state = report.state
        let health = report.healthPercent ?? 0
        let formatter = model.settings.formatter
        return CardShell(title: L10n.pick("Kapacitás", "Capacity"), symbol: "battery.75percent") {
            HStack(alignment: .center, spacing: 18) {
                RingGauge(fraction: health / 100, color: healthColor(health),
                          label: "\(Int(health.rounded()))%", caption: L10n.pick("egészség", "health"))
                    .frame(width: 104, height: 104)
                VStack(alignment: .leading, spacing: 8) {
                    stat(L10n.pick("Most tud", "Holds now"), formatter.string(state.maxCapacity, unit: .milliampHours))
                    if state.designCapacity > 0 {
                        stat(L10n.pick("Gyárilag", "When new"), formatter.string(state.designCapacity, unit: .milliampHours))
                    }
                    stat(L10n.pick("Töltöttség", "Charge"), "\(Int(state.chargePercent.rounded()))%")
                }
            }
        }
    }

    private func cyclesCard(_ report: BatteryReport) -> some View {
        let cycles = report.state.cycleCount ?? 0
        let budget = report.state.designCycleCount ?? 1000
        let fraction = min(1, cycles / budget)
        return CardShell(title: L10n.pick("Töltési ciklusok", "Charge cycles"), symbol: "arrow.triangle.2.circlepath") {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(Int(cycles))").font(.system(size: 40, weight: .semibold, design: .rounded)).monospacedDigit()
                    Text("/ \(Int(budget))").font(.title3).foregroundStyle(.secondary)
                }
                LinearBar(fraction: fraction, color: fraction < 0.7 ? HeatLevel.cool.color
                          : (fraction < 0.9 ? HeatLevel.warm.color : HeatLevel.hot.color))
                Text(L10n.pick("A gyártó \(Int(budget)) ciklusra tervezte. Egy ciklus = összesen 100% feltöltés, akár több részletben.",
                               "Designed for \(Int(budget)) cycles. One cycle = 100% charged in total, even in several parts."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func cellsCard(_ report: BatteryReport) -> some View {
        let imbalance = report.cellImbalance ?? 0
        let unbalanced = imbalance > 0.1
        let low = report.cellVoltages.min() ?? 0
        return CardShell(title: L10n.pick("Cellák", "Cells"), symbol: "square.stack.3d.up") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .bottom, spacing: 14) {
                    ForEach(Array(report.cellVoltages.enumerated()), id: \.offset) { index, voltage in
                        VStack(spacing: 6) {
                            CellBar(voltage: voltage, weak: unbalanced && voltage == low)
                                .frame(width: 34, height: 70)
                            Text(String(format: "%.2f V", voltage)).font(.caption.monospacedDigit())
                            Text("#\(index + 1)").font(.caption2).foregroundStyle(.tertiary)
                        }
                    }
                }
                Text(unbalanced
                     ? L10n.pick(String(format: "Az egyik cella %.2f V-tal lemaradt a többitől: ez kopott cellára utal.", imbalance),
                                 String(format: "One cell trails the others by %.2f V, a sign of a worn cell.", imbalance))
                     : L10n.pick("A cellák feszültsége kiegyenlített.", "The cell voltages are balanced."))
                    .font(.caption)
                    .foregroundStyle(unbalanced ? HeatLevel.warm.color : .secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func powerCard(_ report: BatteryReport) -> some View {
        let state = report.state
        let formatter = model.settings.formatter
        let status: String = if state.isCharging {
            L10n.pick("Töltődik", "Charging")
        } else if state.externalConnected {
            report.fullyCharged ? L10n.pick("Feltöltve, hálózatról megy", "Full, running on power")
                                : L10n.pick("Hálózatról megy", "Running on power")
        } else {
            L10n.pick("Akkuról megy", "Running on battery")
        }
        return CardShell(title: L10n.pick("Áramellátás", "Power"), symbol: "bolt.fill") {
            VStack(alignment: .leading, spacing: 8) {
                Text(status).font(.headline)
                if let watts = report.adapterWatts {
                    stat(L10n.pick("Töltő", "Charger"), "\(Int(watts)) W\(report.adapterName.map { " · \($0)" } ?? "")")
                }
                if abs(state.power) > 0.05 {
                    stat(state.power >= 0 ? L10n.pick("Töltési teljesítmény", "Charge rate")
                                          : L10n.pick("Fogyasztás akkuról", "Drain"),
                         formatter.string(abs(state.power), unit: .watts))
                }
                if let minutes = state.timeRemaining {
                    stat(state.isCharging ? L10n.pick("Teljes töltésig", "Until full")
                                          : L10n.pick("Hátralévő idő", "Time left"),
                         formatter.string(minutes, unit: .minutes))
                }
                if let temperature = state.temperature {
                    stat(L10n.pick("Hőmérséklet", "Temperature"), formatter.string(temperature, unit: .celsius))
                }
            }
        }
    }

    private func detailsCard(_ report: BatteryReport) -> some View {
        CardShell(title: L10n.pick("Adatok", "Details"), symbol: "info.circle") {
            VStack(alignment: .leading, spacing: 8) {
                if let condition = report.condition {
                    stat(L10n.pick("macOS értékelése", "macOS condition"), SensorNames.translate(condition))
                }
                if let manufacturer = report.manufacturer { stat(L10n.pick("Gyártó", "Manufacturer"), manufacturer) }
                if let serial = report.serial { stat(L10n.pick("Sorozatszám", "Serial"), serial).textSelection(.enabled) }
                if let gauge = report.gaugeName { stat(L10n.pick("Mérőchip", "Gauge"), gauge) }
                stat(L10n.pick("Végleges hiba", "Permanent failure"),
                     report.permanentFailure ? L10n.pick("igen", "yes") : L10n.pick("nincs", "none"))
            }
        }
    }

    // MARK: Helpers

    private func stat(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).foregroundStyle(.secondary)
            Spacer(minLength: 12)
            Text(value).monospacedDigit().multilineTextAlignment(.trailing).lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.callout)
    }

    private func healthColor(_ health: Double) -> Color {
        health >= 80 ? HeatLevel.cool.color : (health >= 60 ? HeatLevel.warm.color : HeatLevel.hot.color)
    }
}

private struct CardShell<Content: View>: View {
    let title: String
    let symbol: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(title, systemImage: symbol)
                .font(.headline)
                .foregroundStyle(.primary)
            content
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 190, alignment: .topLeading)
        .card()
    }
}

private struct RingGauge: View {
    let fraction: Double
    let color: Color
    let label: String
    let caption: String

    var body: some View {
        ZStack {
            Circle().stroke(Color.primary.opacity(0.08), lineWidth: 11)
            Circle()
                .trim(from: 0, to: max(0.01, min(1, fraction)))
                .stroke(color.gradient, style: StrokeStyle(lineWidth: 11, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                Text(label).font(.system(size: 24, weight: .semibold, design: .rounded)).monospacedDigit()
                Text(caption).font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}

private struct LinearBar: View {
    let fraction: Double
    let color: Color

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.08))
                Capsule().fill(color.gradient).frame(width: max(6, geometry.size.width * fraction))
            }
        }
        .frame(height: 8)
    }
}

/// A battery-cell glyph filled by voltage between 3.0 V (empty) and 4.3 V (full).
private struct CellBar: View {
    let voltage: Double
    let weak: Bool

    var body: some View {
        let fraction = min(1, max(0.05, (voltage - 3.0) / 1.3))
        let color = weak ? HeatLevel.warm.color : HeatLevel.cool.color
        VStack(spacing: 2) {
            RoundedRectangle(cornerRadius: 2).fill(Color.primary.opacity(0.25)).frame(width: 12, height: 4)
            GeometryReader { geometry in
                ZStack(alignment: .bottom) {
                    RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(Color.primary.opacity(0.25), lineWidth: 1.5)
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(color.gradient)
                        .padding(3)
                        .frame(height: max(8, geometry.size.height * fraction))
                }
            }
        }
    }
}
