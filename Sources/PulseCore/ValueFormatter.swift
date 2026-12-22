import Foundation

/// Temperature unit chosen by the user.
public enum TemperatureScale: String, Codable, CaseIterable, Sendable {
    case celsius
    case fahrenheit

    public func convert(_ celsius: Double) -> Double {
        self == .celsius ? celsius : celsius * 9 / 5 + 32
    }

    public var symbol: String { self == .celsius ? "°C" : "°F" }
}

/// Turns raw readings into short, consistent text.
public struct ValueFormatter: Sendable {
    public var scale: TemperatureScale

    public init(scale: TemperatureScale = .celsius) {
        self.scale = scale
    }

    /// Full value with unit, e.g. "72 °C", "1.2 GB", "34.5 MB/s".
    public func string(_ value: Double, unit: SensorUnit) -> String {
        guard value.isFinite else { return "–" }
        switch unit {
        case .celsius:
            return "\(Self.number(scale.convert(value), decimals: 0)) \(scale.symbol)"
        case .percent:
            return "\(Self.number(value, decimals: value < 10 && value != 0 ? 1 : 0)) %"
        case .watts:
            return "\(Self.number(value, decimals: value < 10 ? 2 : 1)) W"
        case .rpm:
            return "\(Self.number(value, decimals: 0)) RPM"
        case .megahertz:
            return value >= 1000 ? "\(Self.number(value / 1000, decimals: 2)) GHz"
                                 : "\(Self.number(value, decimals: 0)) MHz"
        case .volts:
            return "\(Self.number(value, decimals: 3)) V"
        case .amps:
            return "\(Self.number(value, decimals: 2)) A"
        case .bytes:
            return Self.bytes(value)
        case .bytesPerSecond:
            return "\(Self.bytes(value))/s"
        case .milliampHours:
            return "\(Self.number(value, decimals: 0)) mAh"
        case .wattHours:
            return "\(Self.number(value, decimals: 1)) Wh"
        case .minutes:
            let minutes = Int(value.rounded())
            return minutes >= 60 ? "\(minutes / 60) h \(minutes % 60) min" : "\(minutes) min"
        case .count:
            return Self.number(value, decimals: 0)
        }
    }

    /// Compact form for the menu bar and cards, e.g. "72°", "12%", "4.3k".
    public func compact(_ value: Double, unit: SensorUnit) -> String {
        guard value.isFinite else { return "–" }
        switch unit {
        case .celsius: return "\(Self.number(scale.convert(value), decimals: 0))°"
        case .percent: return "\(Self.number(value, decimals: 0))%"
        case .watts: return "\(Self.number(value, decimals: value < 10 ? 1 : 0))W"
        case .rpm: return value >= 1000 ? "\(Self.number(value / 1000, decimals: 1))k" : Self.number(value, decimals: 0)
        default: return string(value, unit: unit)
        }
    }

    /// Value converted to the display scale (for charts and thresholds in °F).
    public func displayValue(_ value: Double, unit: SensorUnit) -> Double {
        unit == .celsius ? scale.convert(value) : value
    }

    static func number(_ value: Double, decimals: Int) -> String {
        let rounded = (value * pow(10, Double(decimals))).rounded() / pow(10, Double(decimals))
        // Avoid "-0".
        let clean = rounded == 0 ? 0 : rounded
        return fixed(clean, decimals: decimals)
    }

    /// "%.Nf" with a dot, without `String(format:)` and `Locale`: this runs
    /// for every number on screen every second, and the Foundation path was
    /// a measurable share of the app's CPU time.
    static func fixed(_ value: Double, decimals: Int) -> String {
        guard value.isFinite else { return "–" }
        let places = max(0, min(decimals, 6))
        var factor = 1
        for _ in 0..<places { factor *= 10 }
        let scaled = (abs(value) * Double(factor)).rounded()
        guard scaled < 9e15 else { return String(format: "%.\(places)f", value) }
        let total = Int(scaled)
        let whole = total / factor
        var text = (value < 0 && total > 0 ? "-" : "") + String(whole)
        if places > 0 {
            let fraction = String(total % factor)
            text += "." + String(repeating: "0", count: places - fraction.count) + fraction
        }
        return text
    }

    /// Binary units, as macOS shows memory (1 GB = 1024³ bytes).
    static func bytes(_ value: Double) -> String {
        let units = ["B", "KB", "MB", "GB", "TB", "PB"]
        var amount = max(0, value)
        var index = 0
        while amount >= 1024 && index < units.count - 1 {
            amount /= 1024
            index += 1
        }
        let decimals = index == 0 ? 0 : (amount < 10 ? 2 : (amount < 100 ? 1 : 0))
        return "\(number(amount, decimals: decimals)) \(units[index])"
    }
}

/// Colour level of a value, shared by tiles, cards and charts.
public enum HeatLevel: Int, Comparable, Sendable {
    case cool, normal, warm, hot

    public static func < (lhs: HeatLevel, rhs: HeatLevel) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// Temperature thresholds (°C) and how values map to `HeatLevel`.
public struct Thresholds: Codable, Equatable, Sendable {
    public var warm: Double
    public var hot: Double

    public init(warm: Double = 70, hot: Double = 90) {
        self.warm = warm
        self.hot = hot
    }

    public func level(for value: Double, unit: SensorUnit, kind: SensorKind) -> HeatLevel {
        switch (unit, kind) {
        case (.celsius, _):
            if value >= hot { return .hot }
            if value >= warm { return .warm }
            return value < 45 ? .cool : .normal
        case (.percent, .load):
            if value >= 90 { return .hot }
            if value >= 70 { return .warm }
            return value < 15 ? .cool : .normal
        default:
            return .normal
        }
    }
}
