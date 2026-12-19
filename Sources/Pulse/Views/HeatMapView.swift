import PulseCore
import SwiftUI

/// Where the heat is: a top view of the MacBook with a glow over every
/// temperature sensor, coloured by its reading, plus the fans' speeds.
///
/// The positions follow the 15" MacBook Pro logic board layout (fans by the
/// hinge, CPU and GPU between them, battery cells under the palm rest); on
/// other models they are an approximation, which the page says.
struct HeatMapView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let spots = HeatSpot.catalog.compactMap { $0.resolved(in: model.store) }
        let fans = fanReadings
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if spots.isEmpty {
                    ContentUnavailableView(L10n.pick("Nincs hőmérséklet-adat", "No temperature data"),
                                           systemImage: "thermometer.medium.slash")
                        .frame(maxWidth: .infinity, minHeight: 320)
                } else {
                    HeatMapBoard(spots: spots, fans: fans)
                        .aspectRatio(HeatMapBoard.aspect, contentMode: .fit)
                        .frame(maxWidth: 980)
                        .frame(maxWidth: .infinity)
                    HeatLegend()
                        .frame(maxWidth: 980)
                        .frame(maxWidth: .infinity)
                    hottest(spots)
                }
            }
            .padding(20)
        }
    }

    private var fanReadings: [Reading] {
        model.store.readings(of: DeviceIDs.fans)
            .filter { $0.kind == .fan && $0.parentID == nil && $0.unit == .rpm }
    }

    /// The three hottest places, in words.
    private func hottest(_ spots: [ResolvedHeatSpot]) -> some View {
        let top = spots.sorted { $0.temperature > $1.temperature }.prefix(3)
        return HStack(spacing: 12) {
            ForEach(Array(top)) { spot in
                HStack(spacing: 10) {
                    Circle().fill(heatColor(spot.temperature)).frame(width: 10, height: 10)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(spot.title).font(.callout.weight(.medium))
                        Text(spot.sensorName).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    LiveNumber(id: spot.id, value: spot.temperature, style: .body) { "\(Int($0.rounded()))°" }
                }
                .padding(14)
                .card()
            }
        }
        .frame(maxWidth: 980)
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Board

private struct HeatMapBoard: View {
    static let aspect: CGFloat = 1.5
    let spots: [ResolvedHeatSpot]
    let fans: [Reading]

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            ZStack {
                Canvas { context, size in draw(in: &context, size: size) }
                ForEach(spots) { spot in
                    SpotLabel(spot: spot)
                        .position(x: spot.position.x * size.width, y: spot.position.y * size.height)
                }
                ForEach(Array(zip(HeatSpot.fanPositions, fans)), id: \.1.id) { position, fan in
                    FanBadge(fan: fan)
                        .position(x: position.x * size.width, y: position.y * size.height)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.pick("Hőtérkép", "Heat map"))
    }

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let body = CGRect(origin: .zero, size: size).insetBy(dx: 2, dy: 2)
        let shell = Path(roundedRect: body, cornerRadius: size.width * 0.035)

        // Aluminium shell.
        context.fill(shell, with: .linearGradient(
            Gradient(colors: [Color(white: 0.24), Color(white: 0.15)]),
            startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: size.height)))

        // The heat: soft glows that blend where sensors sit close together.
        context.drawLayer { layer in
            layer.clip(to: shell)
            layer.addFilter(.blur(radius: size.width * 0.035))
            layer.blendMode = .plusLighter
            for spot in spots {
                let center = CGPoint(x: spot.position.x * size.width, y: spot.position.y * size.height)
                let radius = size.width * spot.reach
                let color = heatColor(spot.temperature)
                layer.fill(Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius,
                                                  width: radius * 2, height: radius * 2)),
                           with: .radialGradient(Gradient(colors: [color.opacity(0.75), color.opacity(0.3), .clear]),
                                                 center: center, startRadius: 0, endRadius: radius))
            }
        }

        // Keyboard, trackpad and hinge, drawn faintly over the heat.
        let line = Color.white.opacity(0.10)
        let keyboard = CGRect(x: size.width * 0.17, y: size.height * 0.10,
                              width: size.width * 0.66, height: size.height * 0.42)
        context.stroke(Path(roundedRect: keyboard, cornerRadius: 6), with: .color(line), lineWidth: 1)
        let rows = 6, columns = 14
        var keys = Path()
        for row in 1..<rows {
            let y = keyboard.minY + keyboard.height * CGFloat(row) / CGFloat(rows)
            keys.move(to: CGPoint(x: keyboard.minX, y: y))
            keys.addLine(to: CGPoint(x: keyboard.maxX, y: y))
        }
        for column in 1..<columns {
            let x = keyboard.minX + keyboard.width * CGFloat(column) / CGFloat(columns)
            keys.move(to: CGPoint(x: x, y: keyboard.minY))
            keys.addLine(to: CGPoint(x: x, y: keyboard.maxY))
        }
        context.stroke(keys, with: .color(Color.white.opacity(0.05)), lineWidth: 1)
        let trackpad = CGRect(x: size.width * 0.32, y: size.height * 0.60,
                              width: size.width * 0.36, height: size.height * 0.32)
        context.stroke(Path(roundedRect: trackpad, cornerRadius: 10), with: .color(line), lineWidth: 1)
        var hinge = Path()
        hinge.move(to: CGPoint(x: size.width * 0.06, y: body.minY + 1.5))
        hinge.addLine(to: CGPoint(x: size.width * 0.94, y: body.minY + 1.5))
        context.stroke(hinge, with: .color(Color.white.opacity(0.18)), lineWidth: 3)
        context.stroke(shell, with: .color(Color.white.opacity(0.14)), lineWidth: 1)
    }
}

private struct SpotLabel: View {
    let spot: ResolvedHeatSpot

    var body: some View {
        VStack(spacing: 3) {
            HStack(spacing: 5) {
                Text(spot.title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white.opacity(0.85))
                LiveNumber(id: spot.id, value: spot.temperature) { "\(Int($0.rounded()))°" }
                    .environment(\.colorScheme, .dark)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(.black.opacity(0.45), in: Capsule())
            .overlay(Capsule().strokeBorder(heatColor(spot.temperature).opacity(0.7), lineWidth: 1))
            Circle()
                .fill(heatColor(spot.temperature))
                .frame(width: 6, height: 6)
                .shadow(color: heatColor(spot.temperature), radius: 4)
        }
        .help(spot.sensorName)
    }
}

private struct FanBadge: View {
    let fan: Reading

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: "fan.fill")
                .font(.system(size: 22))
                .foregroundStyle(.white.opacity(0.55))
            LiveNumber(id: fan.id, value: fan.value, continuous: true) { "\(Int($0.rounded())) RPM" }
                .environment(\.colorScheme, .dark)
        }
        .padding(10)
        .background(.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 12))
        .help(fan.name)
    }
}

// MARK: - Legend

private struct HeatLegend: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            LinearGradient(stops: heatStops.map { .init(color: $0.color, location: ($0.temperature - 30) / 70) },
                           startPoint: .leading, endPoint: .trailing)
                .frame(height: 8)
                .clipShape(Capsule())
            HStack {
                ForEach([30, 45, 60, 75, 90, 100], id: \.self) { value in
                    Text("\(value)°")
                    if value != 100 { Spacer() }
                }
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
            Text(L10n.pick("A foltok a mért érzékelők megközelítő helyén állnak (15\" MacBook Pro elrendezés), felülnézetből, a billentyűzeten át.",
                           "Spots sit at the approximate sensor positions (15\" MacBook Pro layout), seen from above through the keyboard."))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - Spots

private struct HeatSpot {
    /// SMC keys in order of preference: the first one present is shown.
    let keys: [String]
    let hu: String
    let en: String
    let position: CGPoint
    /// Glow radius, as a share of the board width.
    let reach: CGFloat

    static let catalog: [HeatSpot] = [
        HeatSpot(keys: ["TC0E", "TC0F", "TC0P"], hu: "Processzor", en: "CPU", position: CGPoint(x: 0.42, y: 0.20), reach: 0.17),
        HeatSpot(keys: ["TG0D", "TG0P"], hu: "Videokártya", en: "GPU", position: CGPoint(x: 0.61, y: 0.20), reach: 0.15),
        HeatSpot(keys: ["Th1H", "Th2H"], hu: "Hőcső", en: "Heat pipe", position: CGPoint(x: 0.51, y: 0.07), reach: 0.12),
        HeatSpot(keys: ["TM0P", "TM0S"], hu: "Memória", en: "Memory", position: CGPoint(x: 0.51, y: 0.35), reach: 0.12),
        HeatSpot(keys: ["TPCD", "TP0P"], hu: "Lapkakészlet", en: "Chipset", position: CGPoint(x: 0.31, y: 0.33), reach: 0.11),
        HeatSpot(keys: ["TH0A", "TH0B"], hu: "SSD", en: "SSD", position: CGPoint(x: 0.71, y: 0.36), reach: 0.11),
        HeatSpot(keys: ["TW0P"], hu: "Wi-Fi", en: "Wi-Fi", position: CGPoint(x: 0.23, y: 0.12), reach: 0.09),
        HeatSpot(keys: ["Ts0S", "Ts1S"], hu: "Alsó burkolat", en: "Bottom case", position: CGPoint(x: 0.50, y: 0.52), reach: 0.16),
        HeatSpot(keys: ["TB1T"], hu: "Akkucella 1", en: "Battery cell 1", position: CGPoint(x: 0.22, y: 0.72), reach: 0.16),
        HeatSpot(keys: ["TB2T"], hu: "Akkucella 2", en: "Battery cell 2", position: CGPoint(x: 0.78, y: 0.72), reach: 0.16),
        HeatSpot(keys: ["TB0T"], hu: "Akku", en: "Battery", position: CGPoint(x: 0.50, y: 0.80), reach: 0.16),
        HeatSpot(keys: ["Ts0P"], hu: "Csuklótámasz", en: "Palm rest", position: CGPoint(x: 0.13, y: 0.90), reach: 0.10),
    ]

    /// Left and right fan, by the hinge.
    static let fanPositions = [CGPoint(x: 0.09, y: 0.17), CGPoint(x: 0.91, y: 0.17)]

    @MainActor func resolved(in store: SensorStore) -> ResolvedHeatSpot? {
        for key in keys {
            let suffix = "/smc.\(key)"
            if let reading = store.readings.values.first(where: { $0.id.hasSuffix(suffix) }) {
                return ResolvedHeatSpot(id: reading.id, title: L10n.pick(hu, en), sensorName: reading.name,
                                        temperature: reading.value, position: position, reach: reach)
            }
        }
        return nil
    }
}

private struct ResolvedHeatSpot: Identifiable {
    let id: String
    let title: String
    let sensorName: String
    let temperature: Double
    let position: CGPoint
    let reach: CGFloat
}

// MARK: - Colour scale

private let heatStops: [(temperature: Double, color: Color)] = [
    (30, Color(red: 0.25, green: 0.50, blue: 1.00)),
    (45, Color(red: 0.15, green: 0.78, blue: 0.75)),
    (60, Color(red: 0.62, green: 0.85, blue: 0.22)),
    (75, Color(red: 1.00, green: 0.66, blue: 0.15)),
    (90, Color(red: 1.00, green: 0.27, blue: 0.20)),
    (100, Color(red: 0.88, green: 0.12, blue: 0.48)),
]

/// Blue when cool, through green and amber, to red and magenta when hot.
private func heatColor(_ temperature: Double) -> Color {
    guard let last = heatStops.last, let first = heatStops.first else { return .gray }
    if temperature <= first.temperature { return first.color }
    if temperature >= last.temperature { return last.color }
    let upper = heatStops.firstIndex { $0.temperature >= temperature } ?? heatStops.count - 1
    let low = heatStops[upper - 1], high = heatStops[upper]
    let share = (temperature - low.temperature) / (high.temperature - low.temperature)
    return Color(nsColor: NSColor(low.color).blended(withFraction: share, of: NSColor(high.color)) ?? NSColor(low.color))
}
