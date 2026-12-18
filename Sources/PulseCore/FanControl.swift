import Foundation

/// What the user asked for, per fan. The app writes it, the root fan helper
/// (PulseFanHelper) reads it every second and drives the SMC.
public struct FanControlConfig: Codable, Equatable, Sendable {
    public enum Mode: String, Codable, Sendable, CaseIterable {
        /// The Mac's own control (Pulse does not touch the fan).
        case system
        /// Pulse follows the temperature curve below.
        case auto
        /// A fixed speed, `manualRPM`.
        case manual
    }

    public struct Fan: Codable, Equatable, Sendable {
        public var mode: Mode
        public var manualRPM: Double

        public init(mode: Mode = .system, manualRPM: Double = 0) {
            self.mode = mode
            self.manualRPM = manualRPM
        }
    }

    /// Indexed like the SMC fans (F0, F1...). Missing fans are `.system`.
    public var fans: [Fan]
    /// Auto mode: at or below this temperature the fan runs at its minimum...
    public var quietTemperature: Double
    /// ...and at or above this one at its maximum, linearly in between.
    public var fullTemperature: Double
    /// The most the target may change in a second, so the fan speeds up and
    /// slows down gradually (easier on the bearings, and quieter).
    public var rampRPMPerSecond: Double

    public init(fans: [Fan] = [], quietTemperature: Double = 70, fullTemperature: Double = 95,
                rampRPMPerSecond: Double = 100) {
        self.fans = fans
        self.quietTemperature = quietTemperature
        self.fullTemperature = fullTemperature
        self.rampRPMPerSecond = rampRPMPerSecond
    }

    public func fan(_ index: Int) -> Fan { index < fans.count ? fans[index] : Fan() }

    public var controlsAnything: Bool { fans.contains { $0.mode != .system } }

    /// Brings user-edited or stale values into a safe range.
    public func sanitized() -> FanControlConfig {
        var copy = self
        copy.quietTemperature = quietTemperature.clamped(30, 90)
        copy.fullTemperature = fullTemperature.clamped(copy.quietTemperature + 5, 100)
        copy.rampRPMPerSecond = rampRPMPerSecond.clamped(20, 1000)
        copy.fans = Array(fans.prefix(8))
        return copy
    }
}

/// Where the app and the helper meet. The folder is root's, so the helper
/// writes its status only where no user can plant a link; the config sits
/// in a subfolder the installing user owns, and the helper only reads it.
public enum FanControlFiles {
    public static let folder = URL(fileURLWithPath: "/Library/Application Support/Pulse")
    public static let configFolder = folder.appendingPathComponent("config")
    public static let config = configFolder.appendingPathComponent("fan-control.json")
    public static let status = folder.appendingPathComponent("fan-status.json")
    public static let helperLabel = "app.pulse.fanhelper"
    public static let helperPath = "/Library/PrivilegedHelperTools/app.pulse.fanhelper"
    public static let daemonPlist = "/Library/LaunchDaemons/app.pulse.fanhelper.plist"

    public static func loadConfig() -> FanControlConfig? {
        guard let data = try? Data(contentsOf: config) else { return nil }
        return try? JSONDecoder().decode(FanControlConfig.self, from: data)
    }

    public static func save(_ value: FanControlConfig) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(value).write(to: config, options: .atomic)
    }

    public static func loadStatus() -> FanControlStatus? {
        guard let data = try? Data(contentsOf: status) else { return nil }
        return try? JSONDecoder().decode(FanControlStatus.self, from: data)
    }

    public static var helperInstalled: Bool {
        FileManager.default.fileExists(atPath: helperPath) && FileManager.default.fileExists(atPath: daemonPlist)
    }
}

/// What the helper last did, for the app to show.
public struct FanControlStatus: Codable, Equatable, Sendable {
    public var time: Date
    /// Commanded RPM per fan; nil where the Mac is in control.
    public var targets: [Double?]
    /// The temperature auto mode followed.
    public var temperature: Double?
    /// True while the overheat guard has taken over.
    public var overheat: Bool

    public init(time: Date, targets: [Double?], temperature: Double?, overheat: Bool) {
        self.time = time
        self.targets = targets
        self.temperature = temperature
        self.overheat = overheat
    }
}

/// The control loop's pure logic, one step a second.
public struct FanController: Sendable {
    public struct Limits: Equatable, Sendable {
        public var min: Double
        public var max: Double
        public init(min: Double, max: Double) {
            self.min = min
            self.max = max
        }
    }

    /// Above this every controlled fan goes to full speed at once,
    /// whatever the config says.
    /// Measured on a MacBookPro11,3 (2026-12-19): the filtered die reading
    /// sits at 85-88 °C at light load while single cores spike to 96 °C, and
    /// the Core i7-4870HQ throttles at 100 °C, so the guard acts at 98.
    public static let overheatTemperature = 98.0
    /// ...and it hands back to the config only below this.
    public static let overheatRelease = 90.0

    /// The target currently commanded per fan (nil: the Mac controls it).
    public private(set) var targets: [Double?] = []
    public private(set) var overheat = false

    public init() {}

    /// - Parameters:
    ///   - temperature: the hottest CPU/GPU reading, nil if none could be read.
    ///   - current: each fan's measured RPM, the ramp's starting point.
    ///   - elapsed: seconds since the last step.
    public mutating func step(config raw: FanControlConfig, temperature: Double?, limits: [Limits],
                              current: [Double], elapsed: TimeInterval) -> [Double?] {
        let config = raw.sanitized()
        if let temperature {
            if temperature >= Self.overheatTemperature { overheat = true }
            if temperature < Self.overheatRelease { overheat = false }
        }
        var next: [Double?] = []
        for (index, limit) in limits.enumerated() {
            let fan = config.fan(index)
            var goal: Double?
            switch fan.mode {
            case .system:
                goal = nil
            case .manual:
                goal = fan.manualRPM.clamped(limit.min, limit.max)
            case .auto:
                // No temperature: leave the fan to the Mac rather than guess.
                guard let temperature else { goal = nil; break }
                let span = config.fullTemperature - config.quietTemperature
                let share = ((temperature - config.quietTemperature) / span).clamped(0, 1)
                goal = limit.min + share * (limit.max - limit.min)
            }
            if overheat, goal != nil { goal = limit.max }
            guard let goal else {
                next.append(nil)
                continue
            }
            // Ramp from what is commanded now, or from the measured speed
            // when Pulse just took over.
            let previous = index < targets.count ? targets[index] : nil
            let start = previous ?? (index < current.count ? current[index] : goal)
            let rate = overheat ? max(config.rampRPMPerSecond, 600) : config.rampRPMPerSecond
            let maxStep = rate * max(elapsed, 0.1)
            let stepped = start + (goal - start).clamped(-maxStep, maxStep)
            next.append(stepped.clamped(limit.min, limit.max))
        }
        targets = next
        return next
    }
}

extension Double {
    func clamped(_ low: Double, _ high: Double) -> Double { Swift.min(Swift.max(self, low), high) }
}
