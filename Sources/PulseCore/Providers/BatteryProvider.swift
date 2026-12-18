import Foundation
import IOKit
import IOKit.ps

/// Battery charge, health and power flow from AppleSmartBattery.
public final class BatteryProvider: SensorProvider {
    private let service: io_registry_entry_t

    public init?() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return nil }
        // A desktop Mac can expose the service with no battery behind it.
        guard (IORegistry.property("BatteryInstalled", of: service) as? Bool) ?? true else {
            IOObjectRelease(service)
            return nil
        }
        self.service = service
    }

    deinit {
        IOObjectRelease(service)
    }

    /// The values the readings are computed from, pulled out so the
    /// arithmetic is testable without hardware.
    public struct State: Equatable, Sendable {
        public var currentCapacity: Double     // mAh
        public var maxCapacity: Double         // mAh
        public var designCapacity: Double      // mAh
        public var voltage: Double             // V
        public var amperage: Double            // A, negative while discharging
        public var temperature: Double?        // °C
        public var cycleCount: Double?
        public var designCycleCount: Double?
        public var timeRemaining: Double?      // minutes
        public var isCharging: Bool
        public var externalConnected: Bool

        public var chargePercent: Double {
            guard maxCapacity > 0 else { return 0 }
            return (currentCapacity / maxCapacity * 100).clamped(to: 0...100)
        }

        /// Remaining full-charge capacity relative to the design capacity.
        public var healthPercent: Double? {
            guard designCapacity > 0, maxCapacity > 0 else { return nil }
            return (maxCapacity / designCapacity * 100).clamped(to: 0...200)
        }

        public var power: Double { voltage * amperage }

        public init(currentCapacity: Double, maxCapacity: Double, designCapacity: Double, voltage: Double,
                    amperage: Double, temperature: Double? = nil, cycleCount: Double? = nil,
                    designCycleCount: Double? = nil, timeRemaining: Double? = nil, isCharging: Bool = false,
                    externalConnected: Bool = false) {
            self.currentCapacity = currentCapacity
            self.maxCapacity = maxCapacity
            self.designCapacity = designCapacity
            self.voltage = voltage
            self.amperage = amperage
            self.temperature = temperature
            self.cycleCount = cycleCount
            self.designCycleCount = designCycleCount
            self.timeRemaining = timeRemaining
            self.isCharging = isCharging
            self.externalConnected = externalConnected
        }
    }

    /// Signed values (amperage) sometimes arrive as huge unsigned numbers.
    static func signed(_ value: Any?) -> Double? {
        guard let number = value as? NSNumber else { return nil }
        return Double(Int64(truncatingIfNeeded: number.uint64Value))
    }

    /// Builds the state from the AppleSmartBattery registry properties.
    /// Apple silicon reports CurrentCapacity/MaxCapacity in percent and the
    /// mAh values under AppleRaw*, older Intel Macs report mAh directly.
    static func state(from properties: [String: Any]) -> State? {
        func number(_ key: String) -> Double? { (properties[key] as? NSNumber)?.doubleValue }

        let rawMax = number("AppleRawMaxCapacity") ?? number("NominalChargeCapacity")
        let rawCurrent = number("AppleRawCurrentCapacity")
        let maxValue = number("MaxCapacity")
        let currentValue = number("CurrentCapacity")

        let maxCapacity: Double
        let currentCapacity: Double
        if let rawMax, rawMax > 0, let rawCurrent {
            maxCapacity = rawMax
            currentCapacity = rawCurrent
        } else if let maxValue, maxValue > 100, let currentValue {
            maxCapacity = maxValue
            currentCapacity = currentValue
        } else {
            return nil
        }
        let design = number("DesignCapacity") ?? 0
        let voltage = (number("AppleRawBatteryVoltage") ?? number("Voltage") ?? 0) / 1000
        let amperage = (signed(properties["InstantAmperage"]) ?? signed(properties["Amperage"]) ?? 0) / 1000
        let temperature = number("Temperature").map { $0 / 100 }
        var timeRemaining = number("TimeRemaining")
        if let time = timeRemaining, time <= 0 || time >= 65535 { timeRemaining = nil }
        return State(currentCapacity: currentCapacity, maxCapacity: maxCapacity, designCapacity: design,
                     voltage: voltage, amperage: amperage, temperature: temperature,
                     cycleCount: number("CycleCount"), designCycleCount: number("DesignCycleCount9C"),
                     timeRemaining: timeRemaining, isCharging: (properties["IsCharging"] as? Bool) ?? false,
                     externalConnected: (properties["ExternalConnected"] as? Bool) ?? false)
    }

    /// "Normal", "Service Recommended", ... from the power source API.
    static func condition() -> String? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in list {
            guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue()
                    as? [String: Any] else { continue }
            if let condition = description[kIOPSBatteryHealthConditionKey] as? String, !condition.isEmpty {
                return condition
            }
            if let health = description[kIOPSBatteryHealthKey] as? String {
                return health
            }
        }
        return nil
    }

    private var cachedCondition: (value: String?, time: Date) = (nil, .distantPast)

    public func sample(into builder: inout SampleBuilder, at date: Date) {
        guard let state = Self.state(from: IORegistry.properties(of: service)) else { return }
        if date.timeIntervalSince(cachedCondition.time) > 60 {
            cachedCondition = (Self.condition(), date)
        }
        let id = DeviceIDs.battery
        let status = state.isCharging ? "Charging" : (state.externalConnected ? "On power adapter" : "On battery")
        var detail = status
        if let condition = cachedCondition.value { detail += " · \(condition)" }
        builder.add(Device(id: id, name: "Battery", category: .battery, detail: detail))

        builder.add(Reading(deviceID: id, key: "charge", name: "Charge Level", kind: .battery, unit: .percent,
                            value: state.chargePercent, order: 0))
        if let health = state.healthPercent {
            builder.add(Reading(deviceID: id, key: "health", name: "Health", kind: .battery, unit: .percent,
                                value: health, order: 0))
            builder.add(Reading(deviceID: id, key: "wear", name: "Wear Level", kind: .battery, unit: .percent,
                                value: max(0, 100 - health), order: 1))
        }
        builder.add(Reading(deviceID: id, key: "capacity.current", name: "Remaining Capacity", kind: .battery,
                            unit: .milliampHours, value: state.currentCapacity, order: 2))
        builder.add(Reading(deviceID: id, key: "capacity.full", name: "Full Charge Capacity", kind: .battery,
                            unit: .milliampHours, value: state.maxCapacity, order: 3))
        if state.designCapacity > 0 {
            builder.add(Reading(deviceID: id, key: "capacity.design", name: "Design Capacity", kind: .battery,
                                unit: .milliampHours, value: state.designCapacity, order: 4))
        }
        if let cycles = state.cycleCount {
            builder.add(Reading(deviceID: id, key: "cycles", name: "Cycle Count", kind: .battery, unit: .count,
                                value: cycles, order: 5))
        }
        if let minutes = state.timeRemaining {
            builder.add(Reading(deviceID: id, key: "time", name: state.isCharging ? "Time to Full" : "Time Remaining",
                                kind: .battery, unit: .minutes, value: minutes, order: 6))
        }
        if state.voltage > 0 {
            builder.add(Reading(deviceID: id, key: "voltage", name: "Battery", kind: .voltage, unit: .volts,
                                value: state.voltage, order: 0))
        }
        builder.add(Reading(deviceID: id, key: "current", name: "Battery", kind: .current, unit: .amps,
                            value: state.amperage, order: 0))
        builder.add(Reading(deviceID: id, key: "power", name: state.power >= 0 ? "Charge Rate" : "Discharge Rate",
                            kind: .power, unit: .watts, value: abs(state.power), order: 0))
        if let temperature = state.temperature, SMCCatalog.plausibleTemperature.contains(temperature) {
            builder.add(Reading(deviceID: id, key: "temp", name: "Battery (gauge)", kind: .temperature,
                                unit: .celsius, value: temperature, order: 5))
        }
    }
}
