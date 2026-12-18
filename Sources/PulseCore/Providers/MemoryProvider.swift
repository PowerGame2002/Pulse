import Darwin
import Foundation

/// Physical memory and swap, computed the way Activity Monitor does.
public final class MemoryProvider: SensorProvider {
    private let device: Device
    private let total: UInt64
    private let pageSize: UInt64

    public init() {
        total = SystemInfo.physicalMemory
        var size: vm_size_t = 0
        host_page_size(mach_host_self(), &size)
        pageSize = UInt64(size > 0 ? size : 4096)
        let gigabytes = Double(total) / 1_073_741_824
        device = Device(id: DeviceIDs.memory, name: "Memory", category: .memory,
                        detail: String(format: "%.0f GB", gigabytes))
    }

    /// Page counts that feed the Activity Monitor formula.
    public struct Pages: Equatable, Sendable {
        public var anonymous: UInt64
        public var purgeable: UInt64
        public var wired: UInt64
        public var compressed: UInt64
        public var external: UInt64
        public var free: UInt64
        public var speculative: UInt64

        public init(anonymous: UInt64, purgeable: UInt64, wired: UInt64, compressed: UInt64,
                    external: UInt64, free: UInt64, speculative: UInt64) {
            self.anonymous = anonymous
            self.purgeable = purgeable
            self.wired = wired
            self.compressed = compressed
            self.external = external
            self.free = free
            self.speculative = speculative
        }
    }

    public struct Usage: Equatable, Sendable {
        public var used: UInt64
        public var app: UInt64
        public var wired: UInt64
        public var compressed: UInt64
        public var cached: UInt64
    }

    /// Activity Monitor: Memory Used = App Memory + Wired + Compressed,
    /// where App Memory = internal (anonymous) pages − purgeable pages.
    public static func usage(of pages: Pages, pageSize: UInt64) -> Usage {
        let app = pages.anonymous > pages.purgeable ? pages.anonymous - pages.purgeable : 0
        let used = app + pages.wired + pages.compressed
        return Usage(used: used * pageSize, app: app * pageSize, wired: pages.wired * pageSize,
                     compressed: pages.compressed * pageSize,
                     cached: (pages.external + pages.purgeable) * pageSize)
    }

    private func readPages() -> Pages? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        return Pages(anonymous: UInt64(stats.internal_page_count), purgeable: UInt64(stats.purgeable_count),
                     wired: UInt64(stats.wire_count), compressed: UInt64(stats.compressor_page_count),
                     external: UInt64(stats.external_page_count), free: UInt64(stats.free_count),
                     speculative: UInt64(stats.speculative_count))
    }

    private func readSwap() -> (used: UInt64, total: UInt64)? {
        var swap = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        guard sysctlbyname("vm.swapusage", &swap, &size, nil, 0) == 0 else { return nil }
        return (swap.xsu_used, swap.xsu_total)
    }

    public func sample(into builder: inout SampleBuilder, at date: Date) {
        builder.add(device)
        guard let pages = readPages(), total > 0 else { return }
        let usage = Self.usage(of: pages, pageSize: pageSize)
        let used = min(usage.used, total)
        let id = device.id
        builder.add(Reading(deviceID: id, key: "load", name: "Memory Used", kind: .load, unit: .percent,
                            value: Double(used) / Double(total) * 100, order: 0))
        builder.add(Reading(deviceID: id, key: "used", name: "Used", kind: .memory, unit: .bytes,
                            value: Double(used), order: 0))
        builder.add(Reading(deviceID: id, key: "available", name: "Available", kind: .memory, unit: .bytes,
                            value: Double(total - used), order: 1))
        builder.add(Reading(deviceID: id, key: "app", name: "App Memory", kind: .memory, unit: .bytes,
                            value: Double(usage.app), order: 2, parentID: "\(id)/used"))
        builder.add(Reading(deviceID: id, key: "wired", name: "Wired", kind: .memory, unit: .bytes,
                            value: Double(usage.wired), order: 3, parentID: "\(id)/used"))
        builder.add(Reading(deviceID: id, key: "compressed", name: "Compressed", kind: .memory, unit: .bytes,
                            value: Double(usage.compressed), order: 4, parentID: "\(id)/used"))
        builder.add(Reading(deviceID: id, key: "cached", name: "Cached Files", kind: .memory, unit: .bytes,
                            value: Double(usage.cached), order: 5))
        if let swap = readSwap() {
            builder.add(Reading(deviceID: id, key: "swap", name: "Swap Used", kind: .memory, unit: .bytes,
                                value: Double(swap.used), order: 6))
        }
    }
}
