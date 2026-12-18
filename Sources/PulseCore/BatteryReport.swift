import Foundation
import IOKit
import IOKit.ps

/// A one-off, detailed look at the battery for the battery health page:
/// what the live readings carry plus identity, per-cell data and charger.
public struct BatteryReport: Equatable, Sendable {
    public var state: BatteryProvider.State
    /// "Normal", "Service Recommended", ... (nil when macOS does not say).
    public var condition: String?
    public var cellVoltages: [Double]            // V
    /// Chemical capacity of each cell as the gauge estimates it (mAh).
    public var cellCapacities: [Double]
    public var manufacturer: String?
    public var serial: String?
    public var gaugeName: String?
    public var adapterWatts: Double?
    public var adapterName: String?
    public var fullyCharged: Bool
    public var permanentFailure: Bool

    /// Full-charge capacity relative to the design capacity, 0...100.
    public var healthPercent: Double? { state.healthPercent.map { min($0, 100) } }

    /// Share of the design cycle budget already used (e.g. 647 of 1000).
    public var cyclePercent: Double? {
        guard let cycles = state.cycleCount, let budget = state.designCycleCount, budget > 0 else { return nil }
        return cycles / budget * 100
    }

    /// Largest difference between two cell voltages; above ~0.1 V the pack is unbalanced.
    public var cellImbalance: Double? {
        guard let low = cellVoltages.min(), let high = cellVoltages.max(), cellVoltages.count > 1 else { return nil }
        return high - low
    }

    public enum Verdict: Equatable, Sendable {
        case good, aging, replace
    }

    /// A plain recommendation from health, macOS' own condition and failures.
    public var verdict: Verdict {
        if permanentFailure { return .replace }
        if let condition, condition.localizedCaseInsensitiveContains("service")
            || condition.localizedCaseInsensitiveContains("replace") || condition.localizedCaseInsensitiveContains("fail") {
            return .replace
        }
        guard let health = healthPercent else { return .good }
        if health < 60 { return .replace }
        if health < 80 { return .aging }
        return .good
    }

    public init(state: BatteryProvider.State, condition: String? = nil, cellVoltages: [Double] = [],
                cellCapacities: [Double] = [], manufacturer: String? = nil, serial: String? = nil,
                gaugeName: String? = nil, adapterWatts: Double? = nil, adapterName: String? = nil,
                fullyCharged: Bool = false, permanentFailure: Bool = false) {
        self.state = state
        self.condition = condition
        self.cellVoltages = cellVoltages
        self.cellCapacities = cellCapacities
        self.manufacturer = manufacturer
        self.serial = serial
        self.gaugeName = gaugeName
        self.adapterWatts = adapterWatts
        self.adapterName = adapterName
        self.fullyCharged = fullyCharged
        self.permanentFailure = permanentFailure
    }

    /// Reads the battery now; nil on a Mac without one.
    public static func current() -> BatteryReport? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        var unmanaged: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &unmanaged, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let properties = unmanaged?.takeRetainedValue() as? [String: Any],
              (properties["BatteryInstalled"] as? Bool) ?? true,
              let state = BatteryProvider.state(from: properties) else { return nil }
        return report(state: state, properties: properties, condition: BatteryProvider.condition(),
                      adapter: IOPSCopyExternalPowerAdapterDetails()?.takeRetainedValue() as? [String: Any])
    }

    /// The parsing half of `current()`, separate so it is testable.
    static func report(state: BatteryProvider.State, properties: [String: Any], condition: String?,
                       adapter: [String: Any]?) -> BatteryReport {
        let data = properties["BatteryData"] as? [String: Any] ?? [:]
        func numbers(_ value: Any?) -> [Double] { (value as? [NSNumber])?.map(\.doubleValue) ?? [] }
        let cells = numbers(data["CellVoltage"]).filter { $0 > 0 }.map { $0 / 1000 }
        let qmax = numbers(data["Qmax"]).filter { $0 > 0 }
        let failure = (properties["PermanentFailureStatus"] as? NSNumber)?.intValue ?? 0
        var watts = (adapter?[kIOPSPowerAdapterWattsKey] as? NSNumber)?.doubleValue
        if watts == 0 { watts = nil }
        let adapterName = adapter?["Name"] as? String ?? adapter?["Description"] as? String
        let serial = (properties["BatterySerialNumber"] as? String) ?? (data["Serial"] as? String)
        return BatteryReport(state: state, condition: condition, cellVoltages: cells, cellCapacities: qmax,
                             manufacturer: properties["Manufacturer"] as? String, serial: serial,
                             gaugeName: properties["DeviceName"] as? String, adapterWatts: watts,
                             adapterName: adapterName,
                             fullyCharged: (properties["FullyCharged"] as? Bool) ?? false,
                             permanentFailure: failure != 0)
    }
}
