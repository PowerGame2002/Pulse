import Foundation

/// Temperatures, fans, power, voltage and current from the SMC.
///
/// On Intel Macs this is the main source of thermal data. On Apple silicon the
/// SMC still reports fans and system power; its temperature keys are skipped
/// there in favour of the IOHID sensors (`HIDTemperatureProvider`).
public final class SMCProvider: SensorProvider {
    private let smc: SMC
    private let includeTemperatures: Bool

    private struct Channel {
        let key: String
        let name: String
        let category: DeviceCategory
        let kind: SensorKind
        let unit: SensorUnit
        let order: Int
        let parent: String?
    }

    private var channels: [Channel] = []
    private var fans: [Fan] = []

    private struct Fan {
        let index: Int
        let name: String
        let minRPM: Double
        let maxRPM: Double
    }

    public static let fansDeviceID = "fans"

    public init?(includeTemperatures: Bool) {
        guard let smc = SMC() else { return nil }
        self.smc = smc
        self.includeTemperatures = includeTemperatures
        discover()
    }

    // MARK: Discovery

    private func discover() {
        let keys = smc.allKeys()
        let keySet = Set(keys)

        if includeTemperatures {
            for key in keys where key.hasPrefix("T") && !SMCCatalog.hiddenTemperatures.contains(key) {
                guard let value = smc.read(key), isTemperatureType(value.type),
                      let number = value.number, SMCCatalog.plausibleTemperature.contains(number) else { continue }
                if let core = SMCCatalog.coreIndex(forKey: key) {
                    channels.append(Channel(key: key, name: "Core #\(core)", category: .cpu, kind: .temperature,
                                            unit: .celsius, order: 100 + core, parent: "cores"))
                } else if let entry = SMCCatalog.temperatures[key] {
                    channels.append(Channel(key: key, name: entry.name, category: entry.category, kind: .temperature,
                                            unit: .celsius, order: entry.order, parent: nil))
                } else {
                    channels.append(Channel(key: key, name: "SMC \(key)", category: .system, kind: .temperature,
                                            unit: .celsius, order: 1000, parent: nil))
                }
            }
        }

        let electrical: [(table: [String: SMCCatalog.Entry], kind: SensorKind, unit: SensorUnit)] = [
            (SMCCatalog.power, .power, .watts),
            (SMCCatalog.voltage, .voltage, .volts),
            (SMCCatalog.current, .current, .amps),
        ]
        for group in electrical {
            for (key, entry) in group.table where keySet.contains(key) {
                guard let number = smc.number(key), number.isFinite, number >= 0, number < 1000 else { continue }
                channels.append(Channel(key: key, name: entry.name, category: entry.category, kind: group.kind,
                                        unit: group.unit, order: entry.order, parent: nil))
            }
        }

        discoverFans()
        removeDuplicateNames()
    }

    private func discoverFans() {
        let count = Int(smc.number("FNum") ?? 0)
        guard count > 0, count <= 8 else { return }
        var names: [String] = []
        for index in 0..<count {
            names.append(fanName(index: index) ?? "Fan #\(index + 1)")
        }
        for index in 0..<count {
            let minRPM = smc.number("F\(index)Mn") ?? 0
            let maxRPM = smc.number("F\(index)Mx") ?? 0
            fans.append(Fan(index: index, name: names[index], minRPM: minRPM, maxRPM: maxRPM))
        }
    }

    /// The fan name lives in the F<n>ID struct, after a 4-byte header.
    private func fanName(index: Int) -> String? {
        guard let value = smc.read("F\(index)ID"), value.bytes.count > 4 else { return nil }
        let nameBytes = value.bytes.dropFirst(4).prefix { $0 != 0 }
        let name = String(decoding: nameBytes, as: UTF8.self).trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, name.allSatisfy({ $0.isASCII && !$0.isNewline }) else { return nil }
        return name.prefix(1).uppercased() + name.dropFirst()
    }

    /// The same label used twice (e.g. two "Platform Controller Hub" keys)
    /// gets a number so rows stay distinguishable.
    private func removeDuplicateNames() {
        var seen: [String: Int] = [:]
        channels = channels.map { channel in
            let tag = "\(channel.category.rawValue)|\(channel.kind.rawValue)|\(channel.name)"
            let count = (seen[tag] ?? 0) + 1
            seen[tag] = count
            guard count > 1 else { return channel }
            return Channel(key: channel.key, name: "\(channel.name) \(count)", category: channel.category,
                           kind: channel.kind, unit: channel.unit, order: channel.order, parent: channel.parent)
        }
    }

    private func isTemperatureType(_ type: String) -> Bool {
        type.hasPrefix("sp") || type.hasPrefix("fp") || type == "flt " || type == "ui8 " || type == "ui16"
    }

    // MARK: Sampling

    public func sample(into builder: inout SampleBuilder, at date: Date) {
        for channel in channels {
            guard let value = smc.number(channel.key) else { continue }
            if channel.kind == .temperature, !SMCCatalog.plausibleTemperature.contains(value) { continue }
            let deviceID = DeviceIDs.forCategory(channel.category)
            builder.add(Reading(deviceID: deviceID, key: "smc.\(channel.key)", name: channel.name,
                                kind: channel.kind, unit: channel.unit, value: value, order: channel.order,
                                parentID: channel.parent.map { "\(deviceID)/\($0)" }))
        }
        addCoreSummary(into: &builder)
        sampleFans(into: &builder)
    }

    /// "Cores (Max)" row that groups the per-core temperatures.
    private func addCoreSummary(into builder: inout SampleBuilder) {
        let cores = builder.readings.filter { $0.parentID == "\(DeviceIDs.cpu)/cores" }
        guard let hottest = cores.map(\.value).max() else { return }
        builder.add(Reading(deviceID: DeviceIDs.cpu, key: "cores", name: "Cores (Max)", kind: .temperature,
                            unit: .celsius, value: hottest, order: 0))
    }

    private func sampleFans(into builder: inout SampleBuilder) {
        guard !fans.isEmpty else { return }
        builder.add(Device(id: Self.fansDeviceID, name: "Fans", category: .fans))
        for fan in fans {
            guard let rpm = smc.number("F\(fan.index)Ac"), rpm >= 0, rpm < 20_000 else { continue }
            builder.add(Reading(deviceID: Self.fansDeviceID, key: "fan\(fan.index)", name: fan.name,
                                kind: .fan, unit: .rpm, value: rpm, order: fan.index))
            // The fan's range, nested under its RPM row.
            let parent = "\(Self.fansDeviceID)/fan\(fan.index)"
            if fan.minRPM > 0 {
                builder.add(Reading(deviceID: Self.fansDeviceID, key: "fan\(fan.index).min", name: "Minimum",
                                    kind: .fan, unit: .rpm, value: fan.minRPM, order: 0, parentID: parent))
            }
            if fan.maxRPM > 0 {
                builder.add(Reading(deviceID: Self.fansDeviceID, key: "fan\(fan.index).max", name: "Maximum",
                                    kind: .fan, unit: .rpm, value: fan.maxRPM, order: 1, parentID: parent))
            }
            if fan.maxRPM > fan.minRPM {
                let percent = ((rpm - fan.minRPM) / (fan.maxRPM - fan.minRPM) * 100).clamped(to: 0...100)
                builder.add(Reading(deviceID: Self.fansDeviceID, key: "fan\(fan.index).percent",
                                    name: "\(fan.name)", kind: .load, unit: .percent, value: percent,
                                    order: fan.index))
            }
        }
    }
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
