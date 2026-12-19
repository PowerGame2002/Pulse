import Darwin
import Foundation

/// CPU load per logical core (thread) and in total, from the Mach host API.
public final class CPUProvider: SensorProvider {
    private var history = SlidingWindow<[CoreTicks]>()
    private let device: Device
    private let coreLabels: [String]

    struct CoreTicks: Equatable {
        var user: UInt64
        var system: UInt64
        var idle: UInt64
        var nice: UInt64

        var busy: UInt64 { user + system + nice }
        var total: UInt64 { busy + idle }
    }

    public init() {
        var detail = "\(SystemInfo.physicalCores) cores · \(SystemInfo.logicalCores) threads"
        if let mhz = SystemInfo.nominalCPUMegahertz {
            detail += String(format: " · %.2f GHz", mhz / 1000)
        }
        device = Device(id: DeviceIDs.cpu, name: SystemInfo.cpuName, category: .cpu, detail: detail)
        coreLabels = Self.labels(levels: SystemInfo.performanceLevels, logical: SystemInfo.logicalCores)
        if let ticks = Self.readTicks() { _ = history.push(ticks, at: Date()) }
    }

    /// "P-Core #0", "E-Core #0" on Apple silicon, "Thread #0" on Intel.
    static func labels(levels: [Int], logical: Int) -> [String] {
        guard levels.count >= 2 else { return (0..<logical).map { "Thread #\($0)" } }
        // The kernel numbers efficiency cores first on Apple silicon.
        let performance = levels[0]
        let efficiency = levels[1]
        var labels = (0..<efficiency).map { "E-Core #\($0)" }
        labels += (0..<performance).map { "P-Core #\($0)" }
        while labels.count < logical { labels.append("Core #\(labels.count)") }
        return labels
    }

    static func readTicks() -> [CoreTicks]? {
        var count: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        let result = host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &count, &info, &infoCount)
        guard result == KERN_SUCCESS, let info else { return nil }
        defer {
            let size = vm_size_t(MemoryLayout<integer_t>.stride * Int(infoCount))
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), size)
        }
        let stride = Int(CPU_STATE_MAX)
        return (0..<Int(count)).map { core in
            let base = core * stride
            return CoreTicks(user: UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_USER)])),
                             system: UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_SYSTEM)])),
                             idle: UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_IDLE)])),
                             nice: UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_NICE)])))
        }
    }

    /// Busy share between two tick readings, in percent. Handles counter wrap.
    static func load(from old: CoreTicks, to new: CoreTicks) -> Double? {
        let busy = new.busy &- old.busy
        let total = new.total &- old.total
        guard total > 0, total < UInt64(UInt32.max) else { return nil }
        return (Double(busy) / Double(total) * 100).clamped(to: 0...100)
    }

    public func sample(into builder: inout SampleBuilder, at date: Date) {
        builder.add(device)
        guard let current = Self.readTicks() else { return }
        // Load over the last second, however often it is sampled.
        guard let previous = history.push(current, at: date)?.value,
              current.count == previous.count else { return }

        var totalBusy: UInt64 = 0
        var totalAll: UInt64 = 0
        var userTicks: UInt64 = 0
        var systemTicks: UInt64 = 0
        var maxLoad = 0.0

        for (index, (old, new)) in zip(previous, current).enumerated() {
            totalBusy &+= new.busy &- old.busy
            totalAll &+= new.total &- old.total
            userTicks &+= (new.user &- old.user) &+ (new.nice &- old.nice)
            systemTicks &+= new.system &- old.system
            guard let load = Self.load(from: old, to: new) else { continue }
            maxLoad = max(maxLoad, load)
            let label = index < coreLabels.count ? coreLabels[index] : "Thread #\(index)"
            builder.add(Reading(deviceID: device.id, key: "load.\(index)", name: label, kind: .load,
                                unit: .percent, value: load, order: 100 + index,
                                parentID: "\(device.id)/load.threads"))
        }
        guard totalAll > 0 else { return }
        let all = Double(totalAll)
        builder.add(Reading(deviceID: device.id, key: "load.total", name: "CPU Total", kind: .load,
                            unit: .percent, value: Double(totalBusy) / all * 100, order: 0))
        builder.add(Reading(deviceID: device.id, key: "load.threads", name: "Threads (Max)", kind: .load,
                            unit: .percent, value: maxLoad, order: 1))
        builder.add(Reading(deviceID: device.id, key: "load.user", name: "User", kind: .load,
                            unit: .percent, value: Double(userTicks) / all * 100, order: 2))
        builder.add(Reading(deviceID: device.id, key: "load.system", name: "System", kind: .load,
                            unit: .percent, value: Double(systemTicks) / all * 100, order: 3))
    }
}
