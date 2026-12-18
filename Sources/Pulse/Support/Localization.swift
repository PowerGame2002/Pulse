import Foundation
import PulseCore

/// Interface language. Sensor names stay in English on purpose: they are
/// technical identifiers people search for.
enum AppLanguage: String, CaseIterable, Identifiable, Codable {
    case system
    case hungarian = "hu"
    case english = "en"

    var id: String { rawValue }

    /// The language actually used: the system language if it is Hungarian,
    /// English otherwise.
    var resolved: AppLanguage {
        guard self == .system else { return self }
        let preferred = Locale.preferredLanguages.first?.lowercased() ?? "en"
        return preferred.hasPrefix("hu") ? .hungarian : .english
    }
}

/// All interface strings, keyed by an English identifier.
enum L10n {
    @MainActor static var language: AppLanguage = .system

    /// Inline pair for page-specific text that has no use elsewhere.
    @MainActor static func pick(_ hungarian: String, _ english: String) -> String {
        language.resolved == .hungarian ? hungarian : english
    }

    /// Fan names come from the SMC in English ("Left side", "Fan #2").
    @MainActor static func fanName(_ name: String) -> String {
        guard language.resolved == .hungarian else { return name }
        let lower = name.lowercased()
        if lower.hasPrefix("left") { return "Bal oldali" }
        if lower.hasPrefix("right") { return "Jobb oldali" }
        if lower.hasPrefix("center") || lower.hasPrefix("centre") { return "Középső" }
        if lower.hasPrefix("exhaust") { return "Elszívó" }
        if name.hasPrefix("Fan #") { return "Ventilátor " + name.dropFirst(4) }
        return name
    }

    @MainActor static func t(_ key: Key) -> String {
        let table = language.resolved == .hungarian ? hungarian : english
        return table[key] ?? english[key] ?? key.rawValue
    }

    enum Key: String, CaseIterable {
        // Navigation
        case overview, sensors, favorites, crashWatch, settings
        // Kinds
        case kindTemperature, kindLoad, kindPower, kindFan, kindClock, kindVoltage, kindCurrent
        case kindMemory, kindStorage, kindThroughput, kindBattery, kindInfo
        // Columns
        case columnSensor, columnValue, columnMin, columnMax, columnAverage, columnHistory
        // Actions
        case search, snapshot, startLogging, stopLogging, resetStats, expandAll, collapseAll
        case addFavorite, removeFavorite, showInMenuBar, hideFromMenuBar, hideSensor, showHidden
        case openPulse, quit, openReport, revealInFinder, copyAsText, close
        // Overview
        case now, minimum, maximum, average, lastMinutes, noData, waitingForData
        // Crash watch
        case crashWatchIntro, noIncidents, kernelPanic, appCrash, lastValues, peakValues, likelyCauses
        case noBlackBox, causeCpuOverheat, causeGpuOverheat, causeSsdOverheat, causeFanStopped
        case causeMemoryFull, causeBatteryEmpty, causeHeavyLoad, causeIdle, unexpectedShutdown
        // Settings
        case general, display, menuBar, startup, privacy, language, systemLanguage
        case temperatureUnit, warmThreshold, hotThreshold, updateInterval, compactRows
        case launchAtLogin, launchAtLoginNeedsApp, keepInMenuBar, menuBarSensors, menuBarEmpty
        case privacyText, about, aboutText
        // Snapshot / logging feedback
        case snapshotSaved, snapshotFailed, loggingTo, loggingFailed
        // Channels
        case channelCpuTemp, channelGpuTemp, channelSsdTemp, channelCpuLoad, channelGpuLoad
        case channelMemoryLoad, channelFan, channelPower, channelBattery
        // Fans
        case fansTitle, fanCount, fanAverageHelp, fanRange
    }

    private static let english: [Key: String] = [
        .overview: "Overview", .sensors: "Sensors", .favorites: "Favorites", .crashWatch: "Crash Watch",
        .settings: "Settings",
        .kindTemperature: "Temperatures", .kindLoad: "Load", .kindPower: "Power", .kindFan: "Fans",
        .kindClock: "Clocks", .kindVoltage: "Voltages", .kindCurrent: "Currents", .kindMemory: "Memory",
        .kindStorage: "Data", .kindThroughput: "Throughput", .kindBattery: "Battery", .kindInfo: "Info",
        .columnSensor: "Sensor", .columnValue: "Value", .columnMin: "Min", .columnMax: "Max",
        .columnAverage: "Average", .columnHistory: "History",
        .search: "Search sensors", .snapshot: "Snapshot", .startLogging: "Start CSV Log",
        .stopLogging: "Stop CSV Log", .resetStats: "Reset Min/Max", .expandAll: "Expand All",
        .collapseAll: "Collapse All", .addFavorite: "Add to Favorites", .removeFavorite: "Remove from Favorites",
        .showInMenuBar: "Show in Menu Bar", .hideFromMenuBar: "Remove from Menu Bar", .hideSensor: "Hide Sensor",
        .showHidden: "Show Hidden Sensors", .openPulse: "Open Pulse", .quit: "Quit Pulse",
        .openReport: "Open Report", .revealInFinder: "Show in Finder", .copyAsText: "Copy as Text",
        .close: "Close",
        .now: "Now", .minimum: "Min", .maximum: "Max", .average: "Avg", .lastMinutes: "last 15 minutes",
        .noData: "No data", .waitingForData: "Reading sensors…",
        .crashWatchIntro: "Pulse keeps the last ten minutes of key values on disk. After a kernel panic or a sudden shutdown, you can see what the Mac was doing right before.",
        .noIncidents: "No crashes or panics in the last 30 days.", .kernelPanic: "Kernel panic",
        .appCrash: "App crash", .lastValues: "Last values", .peakValues: "Peak (last 5 min)",
        .likelyCauses: "Likely causes", .noBlackBox: "Pulse was not running at that time, so there is no sensor data.",
        .causeCpuOverheat: "The CPU reached 95 °C or more.", .causeGpuOverheat: "The GPU reached 88 °C or more.",
        .causeSsdOverheat: "The SSD reached 72 °C or more.",
        .causeFanStopped: "The fans were nearly stopped while the CPU was hot.",
        .causeMemoryFull: "Memory was almost full (95 % or more).",
        .causeBatteryEmpty: "The battery was empty.",
        .causeHeavyLoad: "The CPU was under heavy load.", .causeIdle: "The Mac was mostly idle.",
        .unexpectedShutdown: "Unexpected shutdown",
        .general: "General", .display: "Display", .menuBar: "Menu Bar", .startup: "Startup", .privacy: "Privacy",
        .language: "Language", .systemLanguage: "System", .temperatureUnit: "Temperature unit",
        .warmThreshold: "Warm from", .hotThreshold: "Hot from", .updateInterval: "Update interval",
        .compactRows: "Compact rows", .launchAtLogin: "Open Pulse at login",
        .launchAtLoginNeedsApp: "Move Pulse.app to the Applications folder first.",
        .keepInMenuBar: "Keep running in the menu bar when the window is closed",
        .menuBarSensors: "Sensors in the menu bar",
        .menuBarEmpty: "Right-click any temperature, load or power sensor and choose “Show in Menu Bar”.",
        .privacyText: "Everything stays on this Mac. Pulse collects nothing, sends nothing and has no account. It only reads sensors and never writes to the hardware.",
        .about: "About", .aboutText: "A hardware monitor made only for macOS.",
        .snapshotSaved: "Snapshot saved and copied", .snapshotFailed: "Could not save the snapshot",
        .loggingTo: "Logging to", .loggingFailed: "Could not start the CSV log",
        .channelCpuTemp: "CPU temperature", .channelGpuTemp: "GPU temperature", .channelSsdTemp: "SSD temperature",
        .channelCpuLoad: "CPU load", .channelGpuLoad: "GPU load", .channelMemoryLoad: "Memory used",
        .channelFan: "Fan speed", .channelPower: "System power", .channelBattery: "Battery charge",
        .fansTitle: "Fans", .fanCount: "%d fans",
        .fanAverageHelp: "Average speed within the fans' own range (minimum → maximum)",
        .fanRange: "Range",
    ]

    private static let hungarian: [Key: String] = [
        .overview: "Áttekintés", .sensors: "Szenzorok", .favorites: "Kedvencek", .crashWatch: "Crash-figyelő",
        .settings: "Beállítások",
        .kindTemperature: "Hőmérséklet", .kindLoad: "Terhelés", .kindPower: "Fogyasztás", .kindFan: "Ventilátorok",
        .kindClock: "Órajelek", .kindVoltage: "Feszültség", .kindCurrent: "Áramerősség", .kindMemory: "Memória",
        .kindStorage: "Adatmennyiség", .kindThroughput: "Sebesség", .kindBattery: "Akkumulátor", .kindInfo: "Infó",
        .columnSensor: "Szenzor", .columnValue: "Érték", .columnMin: "Min", .columnMax: "Max",
        .columnAverage: "Átlag", .columnHistory: "Előzmény",
        .search: "Szenzor keresése", .snapshot: "Képmentés", .startLogging: "CSV napló indítása",
        .stopLogging: "CSV napló leállítása", .resetStats: "Min/Max nullázása", .expandAll: "Mind kinyit",
        .collapseAll: "Mind becsuk", .addFavorite: "Kedvencekhez", .removeFavorite: "Törlés a kedvencekből",
        .showInMenuBar: "Megjelenítés a menüsorban", .hideFromMenuBar: "Eltávolítás a menüsorból",
        .hideSensor: "Szenzor elrejtése", .showHidden: "Rejtett szenzorok mutatása", .openPulse: "Pulse megnyitása",
        .quit: "Kilépés", .openReport: "Jelentés megnyitása", .revealInFinder: "Megjelenítés a Finderben",
        .copyAsText: "Másolás szövegként", .close: "Bezárás",
        .now: "Most", .minimum: "Min", .maximum: "Max", .average: "Átlag", .lastMinutes: "utolsó 15 perc",
        .noData: "Nincs adat", .waitingForData: "Szenzorok olvasása…",
        .crashWatchIntro: "A Pulse a fontos értékek utolsó tíz percét folyamatosan a lemezre menti. Kernelpánik vagy hirtelen leállás után így látod, mit csinált a gép közvetlenül előtte.",
        .noIncidents: "Az elmúlt 30 napban nem volt összeomlás vagy kernelpánik.", .kernelPanic: "Kernelpánik",
        .appCrash: "Program összeomlása", .lastValues: "Utolsó értékek", .peakValues: "Csúcs (utolsó 5 perc)",
        .likelyCauses: "Valószínű okok", .noBlackBox: "Akkor nem futott a Pulse, ezért nincs szenzoradat.",
        .causeCpuOverheat: "A CPU elérte a 95 °C-ot vagy többet.",
        .causeGpuOverheat: "A GPU elérte a 88 °C-ot vagy többet.",
        .causeSsdOverheat: "Az SSD elérte a 72 °C-ot vagy többet.",
        .causeFanStopped: "A ventilátorok szinte álltak, miközben a CPU forró volt.",
        .causeMemoryFull: "A memória majdnem megtelt (95 % vagy több).",
        .causeBatteryEmpty: "Lemerült az akkumulátor.",
        .causeHeavyLoad: "A CPU erős terhelés alatt volt.", .causeIdle: "A gép nagyrészt üresjáratban volt.",
        .unexpectedShutdown: "Váratlan leállás",
        .general: "Általános", .display: "Megjelenítés", .menuBar: "Menüsor", .startup: "Indítás",
        .privacy: "Adatvédelem", .language: "Nyelv", .systemLanguage: "Rendszer", .temperatureUnit: "Hőmérséklet egysége",
        .warmThreshold: "Meleg ettől", .hotThreshold: "Forró ettől", .updateInterval: "Frissítési idő",
        .compactRows: "Kompakt sorok", .launchAtLogin: "A Pulse induljon el bejelentkezéskor",
        .launchAtLoginNeedsApp: "Előbb tedd a Pulse.app-ot az Alkalmazások mappába.",
        .keepInMenuBar: "Ablak bezárása után fusson tovább a menüsorban",
        .menuBarSensors: "Szenzorok a menüsorban",
        .menuBarEmpty: "Bármely hőmérséklet-, terhelés- vagy fogyasztásszenzoron jobb klikk, majd „Megjelenítés a menüsorban”.",
        .privacyText: "Minden ezen a gépen marad. A Pulse semmit nem gyűjt, semmit nem küld el, és nincs fiók. Csak olvassa a szenzorokat, a hardverre soha nem ír.",
        .about: "Névjegy", .aboutText: "Hardvermonitor, kizárólag macOS-re.",
        .snapshotSaved: "Kép elmentve és vágólapra másolva", .snapshotFailed: "Nem sikerült menteni a képet",
        .loggingTo: "Naplózás ide:", .loggingFailed: "Nem sikerült elindítani a CSV naplót",
        .channelCpuTemp: "CPU hőfok", .channelGpuTemp: "GPU hőfok", .channelSsdTemp: "SSD hőfok",
        .channelCpuLoad: "CPU terhelés", .channelGpuLoad: "GPU terhelés", .channelMemoryLoad: "Memória",
        .channelFan: "Ventilátor", .channelPower: "Rendszer fogyasztás", .channelBattery: "Akku töltöttség",
        .fansTitle: "Ventilátorok", .fanCount: "%d ventilátor",
        .fanAverageHelp: "Átlagos fordulat a ventilátorok saját tartományában (minimum → maximum)",
        .fanRange: "Tartomány",
    ]
}

// MARK: - Labels for core types

extension SensorKind {
    @MainActor var label: String {
        let key: L10n.Key = switch self {
        case .temperature: .kindTemperature
        case .load: .kindLoad
        case .power: .kindPower
        case .fan: .kindFan
        case .clock: .kindClock
        case .voltage: .kindVoltage
        case .current: .kindCurrent
        case .memory: .kindMemory
        case .storage: .kindStorage
        case .throughput: .kindThroughput
        case .battery: .kindBattery
        case .info: .kindInfo
        }
        return L10n.t(key)
    }

    var symbol: String {
        switch self {
        case .temperature: "thermometer.medium"
        case .load: "gauge.with.dots.needle.33percent"
        case .power: "bolt"
        case .fan: "fan"
        case .clock: "metronome"
        case .voltage: "bolt.batteryblock"
        case .current: "arrow.right.circle"
        case .memory: "memorychip"
        case .storage: "tray.full"
        case .throughput: "arrow.up.arrow.down"
        case .battery: "battery.75percent"
        case .info: "info.circle"
        }
    }
}

extension CauseAnalyzer.Cause {
    @MainActor var label: String {
        let key: L10n.Key = switch self {
        case .cpuOverheat: .causeCpuOverheat
        case .gpuOverheat: .causeGpuOverheat
        case .ssdOverheat: .causeSsdOverheat
        case .fanStopped: .causeFanStopped
        case .memoryFull: .causeMemoryFull
        case .batteryEmpty: .causeBatteryEmpty
        case .heavyLoad: .causeHeavyLoad
        case .idle: .causeIdle
        }
        return L10n.t(key)
    }
}

extension BlackBoxChannel {
    @MainActor var label: String {
        let key: L10n.Key = switch self {
        case .cpuTemperature: .channelCpuTemp
        case .gpuTemperature: .channelGpuTemp
        case .ssdTemperature: .channelSsdTemp
        case .cpuLoad: .channelCpuLoad
        case .gpuLoad: .channelGpuLoad
        case .memoryLoad: .channelMemoryLoad
        case .fanSpeed: .channelFan
        case .systemPower: .channelPower
        case .batteryCharge: .channelBattery
        }
        return L10n.t(key)
    }
}
