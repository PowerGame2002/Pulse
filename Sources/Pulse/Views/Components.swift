import Charts
import PulseCore
import SwiftUI

// MARK: - Colours

extension HeatLevel {
    var color: Color {
        switch self {
        case .cool: Color(red: 0.20, green: 0.75, blue: 0.90)
        case .normal: Color(red: 0.25, green: 0.80, blue: 0.45)
        case .warm: Color(red: 0.98, green: 0.72, blue: 0.20)
        case .hot: Color(red: 0.95, green: 0.30, blue: 0.30)
        }
    }
}

enum Palette {
    static func accent(for category: DeviceCategory) -> Color {
        switch category {
        case .cpu: Color(red: 0.36, green: 0.55, blue: 1.00)
        case .gpu: Color(red: 0.62, green: 0.42, blue: 0.98)
        case .memory: Color(red: 0.20, green: 0.78, blue: 0.70)
        case .storage, .volume: Color(red: 0.98, green: 0.58, blue: 0.25)
        case .battery: Color(red: 0.30, green: 0.80, blue: 0.40)
        case .fans: Color(red: 0.30, green: 0.70, blue: 0.95)
        case .network: Color(red: 0.95, green: 0.40, blue: 0.60)
        case .system: Color(red: 0.60, green: 0.62, blue: 0.68)
        }
    }
}

// MARK: - Sparkline

/// A small area chart of a sensor's recent history.
struct Sparkline: View {
    let points: [HistoryPoint]
    var color: Color
    var domain: ClosedRange<Double>?

    var body: some View {
        if points.count < 2 {
            Rectangle().fill(.quaternary.opacity(0.3)).frame(height: 1)
                .frame(maxHeight: .infinity, alignment: .bottom)
        } else {
            Chart(points, id: \.time) { point in
                AreaMark(x: .value("t", point.time), yStart: .value("min", lowerBound),
                         yEnd: .value("v", point.value))
                    .foregroundStyle(LinearGradient(colors: [color.opacity(0.35), color.opacity(0.02)],
                                                    startPoint: .top, endPoint: .bottom))
                    .interpolationMethod(.monotone)
                LineMark(x: .value("t", point.time), y: .value("v", point.value))
                    .foregroundStyle(color)
                    .lineStyle(StrokeStyle(lineWidth: 1.4, lineCap: .round))
                    .interpolationMethod(.monotone)
            }
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .chartLegend(.hidden)
            .chartYScale(domain: resolvedDomain)
        }
    }

    private var lowerBound: Double { resolvedDomain.lowerBound }

    private var resolvedDomain: ClosedRange<Double> {
        if let domain { return domain }
        let values = points.map(\.value)
        let low = values.min() ?? 0
        let high = values.max() ?? 1
        let padding = max((high - low) * 0.15, 0.5)
        return max(0, low - padding)...(high + padding)
    }
}

// MARK: - Temperature tile

/// The coloured value tile used in cards and the menu bar.
struct HeatTile: View {
    let text: String
    let level: HeatLevel
    var size: CGFloat = 15

    var body: some View {
        Text(text)
            .font(.system(size: size, weight: .bold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(.white)
            .padding(.horizontal, size * 0.5)
            .padding(.vertical, size * 0.22)
            .background(level.color.gradient, in: RoundedRectangle(cornerRadius: size * 0.4, style: .continuous))
    }
}

// MARK: - Card background

struct CardBackground: ViewModifier {
    var highlighted = false

    func body(content: Content) -> some View {
        content
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(highlighted ? Color.accentColor.opacity(0.8) : Color.primary.opacity(0.07),
                                  lineWidth: highlighted ? 2 : 1)
            )
    }
}

extension View {
    func card(highlighted: Bool = false) -> some View {
        modifier(CardBackground(highlighted: highlighted))
    }
}

// MARK: - Toast

struct ToastView: View {
    let toast: AppModel.Toast

    var body: some View {
        Label(toast.message, systemImage: toast.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
            .font(.callout.weight(.medium))
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(.regularMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(.primary.opacity(0.1)))
            .foregroundStyle(toast.isError ? Color.orange : Color.primary)
            .shadow(color: .black.opacity(0.15), radius: 10, y: 4)
    }
}
