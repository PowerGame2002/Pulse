import CPulseSystem
import Foundation

/// Apple silicon temperature sensors, read through the IOHID event system.
///
/// Sensor names look like "pACC MTR Temp Sensor3", "GPU MTR Temp Sensor1",
/// "NAND CH0 temp" or "gas gauge battery". They are grouped into devices by
/// prefix, and the CPU clusters get an average and a maximum row.
public final class HIDTemperatureProvider: SensorProvider {
    public init?() {
        // Only worth running where the sensors exist.
        guard let list = pulse_hid_copy_temperatures()?.takeRetainedValue() as? [[String: Any]],
              !list.isEmpty else { return nil }
    }

    struct Classified: Equatable {
        let category: DeviceCategory
        let name: String
        let order: Int
        let parent: String?
    }

    /// Maps a raw IOHID sensor name to a device and a readable label.
    static func classify(_ raw: String) -> Classified? {
        let lower = raw.lowercased()
        let number = raw.split(whereSeparator: { !$0.isNumber }).last.flatMap { Int($0) } ?? 0
        if lower.hasPrefix("pacc") {
            return Classified(category: .cpu, name: "P-Core Cluster Sensor \(number)", order: 100 + number,
                              parent: "pcores")
        }
        if lower.hasPrefix("eacc") {
            return Classified(category: .cpu, name: "E-Core Cluster Sensor \(number)", order: 200 + number,
                              parent: "ecores")
        }
        if lower.hasPrefix("pmu tdie") || lower.hasPrefix("pmu2 tdie") {
            return Classified(category: .cpu, name: "SoC Die \(number)", order: 300 + number, parent: "soc")
        }
        if lower.hasPrefix("gpu") {
            return Classified(category: .gpu, name: "GPU Sensor \(number)", order: 100 + number, parent: "gpusensors")
        }
        if lower.hasPrefix("nand") {
            return Classified(category: .storage, name: "NAND", order: 1, parent: nil)
        }
        if lower.contains("battery") {
            return Classified(category: .battery, name: "Battery", order: 1, parent: nil)
        }
        if lower.hasPrefix("ane") {
            return Classified(category: .cpu, name: "Neural Engine", order: 20, parent: nil)
        }
        if lower.hasPrefix("isp") {
            return Classified(category: .system, name: "Image Signal Processor", order: 10, parent: nil)
        }
        if lower.hasPrefix("pmu tcal") || lower.hasPrefix("pmu2 tcal") {
            // Calibration channels, not real temperatures.
            return nil
        }
        return Classified(category: .system, name: raw, order: 1000, parent: nil)
    }

    public func sample(into builder: inout SampleBuilder, at date: Date) {
        guard let list = pulse_hid_copy_temperatures()?.takeRetainedValue() as? [[String: Any]] else { return }

        var groups: [String: (device: String, values: [Double])] = [:]
        var nameCounts: [String: Int] = [:]

        for entry in list {
            guard let raw = entry["name"] as? String, let value = entry["value"] as? Double,
                  SMCCatalog.plausibleTemperature.contains(value),
                  let info = Self.classify(raw) else { continue }
            let deviceID = DeviceIDs.forCategory(info.category)
            let count = (nameCounts["\(deviceID)|\(info.name)"] ?? 0) + 1
            nameCounts["\(deviceID)|\(info.name)"] = count
            let name = count > 1 ? "\(info.name) (\(count))" : info.name
            let key = "hid.\(raw.replacingOccurrences(of: " ", with: "_")).\(count)"
            builder.add(Reading(deviceID: deviceID, key: key, name: name, kind: .temperature, unit: .celsius,
                                value: value, order: info.order,
                                parentID: info.parent.map { "\(deviceID)/\($0)" }))
            if let parent = info.parent {
                groups[parent, default: (deviceID, [])].values.append(value)
                groups[parent]?.device = deviceID
            }
        }

        let titles = ["pcores": "P-Cores", "ecores": "E-Cores", "soc": "SoC", "gpusensors": "GPU"]
        for (parent, group) in groups.sorted(by: { $0.key < $1.key }) where !group.values.isEmpty {
            let title = titles[parent] ?? parent
            let order = ["pcores": 1, "ecores": 2, "soc": 3, "gpusensors": 1][parent] ?? 50
            builder.add(Reading(deviceID: group.device, key: parent, name: "\(title) (Max)", kind: .temperature,
                                unit: .celsius, value: group.values.max() ?? 0, order: order))
            builder.add(Reading(deviceID: group.device, key: "\(parent).avg", name: "\(title) (Average)",
                                kind: .temperature, unit: .celsius,
                                value: group.values.reduce(0, +) / Double(group.values.count), order: order + 10))
        }
    }
}
