import Darwin
import Foundation

/// Thin, typed wrappers around sysctl.
public enum SystemInfo {
    public static func string(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        let bytes = buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
        let value = String(decoding: bytes, as: UTF8.self)
        return value.isEmpty ? nil : value
    }

    public static func int(_ name: String) -> Int? {
        var value: Int64 = 0
        var size = MemoryLayout<Int64>.size
        guard sysctlbyname(name, &value, &size, nil, 0) == 0 else { return nil }
        // Some keys are 32-bit; the kernel writes only `size` bytes.
        if size == MemoryLayout<Int32>.size {
            return Int(Int32(truncatingIfNeeded: value))
        }
        return Int(value)
    }

    public static var isAppleSilicon: Bool {
        #if arch(arm64)
        return true
        #else
        // A Rosetta-translated build still runs on Apple silicon.
        return int("sysctl.proc_translated") == 1
        #endif
    }

    public static var cpuName: String {
        cleanCPUName(string("machdep.cpu.brand_string") ?? "CPU")
    }

    /// "Intel(R) Core(TM) i7-4870HQ CPU @ 2.50GHz" → "Intel Core i7-4870HQ".
    /// The clock is shown separately, so it is dropped from the name.
    public static func cleanCPUName(_ raw: String) -> String {
        var name = raw
        if let at = name.range(of: " @ ") { name = String(name[..<at.lowerBound]) }
        if name.hasSuffix(" CPU") { name = String(name.dropLast(4)) }
        return name
            .replacingOccurrences(of: "(R)", with: "")
            .replacingOccurrences(of: "(TM)", with: "")
            .replacingOccurrences(of: "  ", with: " ")
            .trimmingCharacters(in: .whitespaces)
    }

    public static var modelIdentifier: String { string("hw.model") ?? "Mac" }

    public static var physicalCores: Int { int("hw.physicalcpu") ?? ProcessInfo.processInfo.processorCount }

    public static var logicalCores: Int { int("hw.logicalcpu") ?? ProcessInfo.processInfo.processorCount }

    /// Nominal CPU clock in MHz (Intel only; Apple silicon does not publish it).
    public static var nominalCPUMegahertz: Double? {
        guard let hz = int("hw.cpufrequency"), hz > 0 else { return nil }
        return Double(hz) / 1_000_000
    }

    /// Logical CPU counts of the performance levels (Apple silicon):
    /// [P-cores, E-cores]. Empty on Intel.
    public static var performanceLevels: [Int] {
        guard let levels = int("hw.nperflevels"), levels > 1 else { return [] }
        return (0..<levels).compactMap { int("hw.perflevel\($0).logicalcpu") }
    }

    public static var physicalMemory: UInt64 { ProcessInfo.processInfo.physicalMemory }

    public static var bootTime: Date? {
        var time = timeval()
        var size = MemoryLayout<timeval>.size
        guard sysctlbyname("kern.boottime", &time, &size, nil, 0) == 0 else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(time.tv_sec) + TimeInterval(time.tv_usec) / 1_000_000)
    }
}
