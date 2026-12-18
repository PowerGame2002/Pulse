import Darwin
import Foundation

/// CPU and memory use per running program, as Activity Monitor shows it.
/// Helper processes are folded into the app bundle they live in, so
/// "Google Chrome" is one row instead of twenty "Chrome Helper" rows.
///
/// Only processes of the current user can be inspected without privileges;
/// system daemons owned by root are left out.
public final class ProcessMonitor {
    public struct Usage: Identifiable, Equatable, Sendable {
        /// Bundle path for apps, executable path otherwise.
        public let id: String
        public let name: String
        /// Path of the .app bundle when the program is an app.
        public let bundlePath: String?
        public var pids: [pid_t]
        /// Percent of one core, like Activity Monitor (can exceed 100).
        public var cpu: Double
        /// Physical memory footprint in bytes.
        public var memory: Double
        /// Energy-relevant wakeups per second (idle + interrupt).
        public var wakeups: Double
    }

    private struct Ticks {
        var cpu: UInt64
        var wakeups: UInt64
    }

    private var previous: [pid_t: Ticks] = [:]
    private var previousTime: UInt64 = 0
    private let timebase: Double

    public init() {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        timebase = Double(info.numer) / Double(info.denom)
    }

    /// Takes a sample and returns usage since the previous call; the first
    /// call only primes the counters and reports zero CPU.
    public func sample() -> [Usage] {
        let now = mach_absolute_time()
        let elapsed = previousTime == 0 ? 0 : Double(now - previousTime) * timebase  // ns
        var current: [pid_t: Ticks] = [:]
        var groups: [String: Usage] = [:]

        for pid in Self.allPIDs() where pid > 0 {
            var info = rusage_info_v2()
            let status = withUnsafeMutablePointer(to: &info) { pointer in
                pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                    proc_pid_rusage(pid, RUSAGE_INFO_V2, $0)
                }
            }
            guard status == 0 else { continue }
            let ticks = Ticks(cpu: info.ri_user_time + info.ri_system_time,
                              wakeups: info.ri_pkg_idle_wkups + info.ri_interrupt_wkups)
            current[pid] = ticks

            var cpu = 0.0
            var wakeups = 0.0
            if elapsed > 0, let before = previous[pid], ticks.cpu >= before.cpu {
                cpu = Double(ticks.cpu - before.cpu) * timebase / elapsed * 100
                wakeups = Double(ticks.wakeups &- before.wakeups) / (elapsed / 1_000_000_000)
            }
            let (id, name, bundle) = Self.identity(of: pid)
            if var group = groups[id] {
                group.pids.append(pid)
                group.cpu += cpu
                group.memory += Double(info.ri_phys_footprint)
                group.wakeups += wakeups
                groups[id] = group
            } else {
                groups[id] = Usage(id: id, name: name, bundlePath: bundle, pids: [pid], cpu: cpu,
                                   memory: Double(info.ri_phys_footprint), wakeups: wakeups)
            }
        }
        previous = current
        previousTime = now
        return Array(groups.values)
    }

    static func allPIDs() -> [pid_t] {
        let count = proc_listallpids(nil, 0)
        guard count > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(count) + 64)
        let filled = pids.withUnsafeMutableBufferPointer {
            proc_listallpids($0.baseAddress, Int32($0.count * MemoryLayout<pid_t>.size))
        }
        return Array(pids.prefix(Int(max(0, filled))))
    }

    /// Group key, display name and bundle path for a process.
    static func identity(of pid: pid_t) -> (String, String, String?) {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        let path = length > 0 ? String(cString: buffer) : ""
        if let bundle = outermostBundle(in: path) {
            let name = (bundle as NSString).lastPathComponent.replacingOccurrences(of: ".app", with: "")
            return (bundle, name, bundle)
        }
        var name = [CChar](repeating: 0, count: 256)
        proc_name(pid, &name, UInt32(name.count))
        let short = String(cString: name)
        let display = short.isEmpty ? (path as NSString).lastPathComponent : short
        return (path.isEmpty ? "pid:\(pid)" : path, display.isEmpty ? "PID \(pid)" : display, nil)
    }

    /// "/Applications/Foo.app/Contents/Frameworks/Bar.app/..." → "/Applications/Foo.app".
    static func outermostBundle(in path: String) -> String? {
        guard let range = path.range(of: ".app/") ?? (path.hasSuffix(".app") ? path.range(of: ".app") : nil) else {
            return nil
        }
        return String(path[..<range.upperBound]).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            .withLeadingSlash
    }
}

private extension String {
    var withLeadingSlash: String { hasPrefix("/") ? self : "/" + self }
}
