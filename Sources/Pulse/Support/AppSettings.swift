import Foundation
import Observation
import PulseCore

/// User preferences, persisted to UserDefaults on every change.
@MainActor
@Observable
final class AppSettings {
    private let defaults: UserDefaults

    var language: AppLanguage { didSet { save(language.rawValue, .language); L10n.language = language } }
    var temperatureScale: TemperatureScale { didSet { save(temperatureScale.rawValue, .temperatureScale) } }
    var warmThreshold: Double { didSet { save(warmThreshold, .warmThreshold) } }
    var hotThreshold: Double { didSet { save(hotThreshold, .hotThreshold) } }
    var updateInterval: Double { didSet { save(updateInterval, .updateInterval) } }
    var compactRows: Bool { didSet { save(compactRows, .compactRows) } }
    var keepInMenuBar: Bool { didSet { save(keepInMenuBar, .keepInMenuBar) } }
    var menuBarSensors: [String] { didSet { save(menuBarSensors, .menuBarSensors) } }
    var favorites: [String] { didSet { save(favorites, .favorites) } }
    var hiddenSensors: Set<String> { didSet { save(Array(hiddenSensors), .hiddenSensors) } }
    var hiddenKinds: Set<String> { didSet { save(Array(hiddenKinds), .hiddenKinds) } }
    /// Overview card → reading id shown in its chart.
    var cardMetrics: [String: String] { didSet { save(cardMetrics, .cardMetrics) } }

    private enum Key: String {
        case language, temperatureScale, warmThreshold, hotThreshold, updateInterval, compactRows
        case keepInMenuBar, menuBarSensors, favorites, hiddenSensors, hiddenKinds, cardMetrics
    }

    static let defaultMenuBarSensors = ["\(DeviceIDs.cpu)/cores", "\(DeviceIDs.cpu)/pcores",
                                        "\(DeviceIDs.cpu)/load.total", "\(DeviceIDs.memory)/used", "fans/fan0"]

    /// The saved menu bar sensors; 0.7.1 added memory, offered once to
    /// existing setups.
    private static func migratedMenuBarSensors(_ defaults: UserDefaults) -> [String] {
        var sensors = defaults.stringArray(forKey: Key.menuBarSensors.rawValue) ?? defaultMenuBarSensors
        guard !defaults.bool(forKey: "migratedMenuBarMemory") else { return sensors }
        defaults.set(true, forKey: "migratedMenuBarMemory")
        let memory = "\(DeviceIDs.memory)/used"
        if !sensors.contains(memory) {
            // After the CPU load if shown, else before the fan, else last.
            let load = sensors.firstIndex(of: "\(DeviceIDs.cpu)/load.total").map { $0 + 1 }
            let fan = sensors.firstIndex { $0.hasPrefix("\(DeviceIDs.fans)/") }
            sensors.insert(memory, at: load ?? fan ?? sensors.endIndex)
            defaults.set(sensors, forKey: Key.menuBarSensors.rawValue)
        }
        return sensors
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        language = AppLanguage(rawValue: defaults.string(forKey: Key.language.rawValue) ?? "") ?? .system
        temperatureScale = TemperatureScale(rawValue: defaults.string(forKey: Key.temperatureScale.rawValue) ?? "")
            ?? .celsius
        warmThreshold = defaults.object(forKey: Key.warmThreshold.rawValue) as? Double ?? 70
        hotThreshold = defaults.object(forKey: Key.hotThreshold.rawValue) as? Double ?? 90
        updateInterval = defaults.object(forKey: Key.updateInterval.rawValue) as? Double ?? 1
        compactRows = defaults.bool(forKey: Key.compactRows.rawValue)
        keepInMenuBar = defaults.object(forKey: Key.keepInMenuBar.rawValue) as? Bool ?? true
        menuBarSensors = Self.migratedMenuBarSensors(defaults)
        favorites = defaults.stringArray(forKey: Key.favorites.rawValue) ?? []
        hiddenSensors = Set(defaults.stringArray(forKey: Key.hiddenSensors.rawValue) ?? [])
        hiddenKinds = Set(defaults.stringArray(forKey: Key.hiddenKinds.rawValue) ?? [])
        cardMetrics = defaults.dictionary(forKey: Key.cardMetrics.rawValue) as? [String: String] ?? [:]
        L10n.language = language
    }

    var thresholds: Thresholds { Thresholds(warm: warmThreshold, hot: hotThreshold) }

    var formatter: ValueFormatter { ValueFormatter(scale: temperatureScale) }

    func toggleFavorite(_ id: String) {
        if let index = favorites.firstIndex(of: id) {
            favorites.remove(at: index)
        } else {
            favorites.append(id)
        }
    }

    func toggleMenuBar(_ id: String) {
        if let index = menuBarSensors.firstIndex(of: id) {
            menuBarSensors.remove(at: index)
        } else {
            menuBarSensors.append(id)
        }
    }

    private func save(_ value: Any, _ key: Key) {
        defaults.set(value, forKey: key.rawValue)
    }
}
