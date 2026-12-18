import Darwin
import Foundation
import SystemConfiguration

/// Download and upload speed per network interface.
///
/// Counters come from the routing socket (`NET_RT_IFLIST2`), which carries
/// 64-bit byte counts; `getifaddrs` only has 32-bit ones that wrap at 4 GB.
public final class NetworkProvider: SensorProvider {
    private var meter = RateMeter()
    private var baseline: [String: (rx: UInt64, tx: UInt64)] = [:]
    private var displayNames: [String: String] = [:]
    private var lastNameScan = Date.distantPast

    public init() {}

    struct Counters: Equatable {
        let name: String
        let rx: UInt64
        let tx: UInt64
        let isUp: Bool
    }

    /// Virtual and internal interfaces that never interest a user.
    static func isHidden(_ name: String) -> Bool {
        let prefixes = ["lo", "utun", "awdl", "llw", "bridge", "ap", "anpi", "gif", "stf", "ipsec", "vmenet", "XHC"]
        return prefixes.contains { name.hasPrefix($0) }
    }

    static func readCounters() -> [Counters] {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var length = 0
        guard sysctl(&mib, UInt32(mib.count), nil, &length, nil, 0) == 0, length > 0 else { return [] }
        var buffer = [UInt8](repeating: 0, count: length)
        guard sysctl(&mib, UInt32(mib.count), &buffer, &length, nil, 0) == 0 else { return [] }

        var result: [Counters] = []
        var offset = 0
        buffer.withUnsafeBytes { raw in
            while offset + MemoryLayout<if_msghdr>.size <= length {
                let header = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr.self)
                let messageLength = Int(header.ifm_msglen)
                guard messageLength > 0 else { break }
                defer { offset += messageLength }
                guard Int32(header.ifm_type) == RTM_IFINFO2,
                      offset + MemoryLayout<if_msghdr2>.size <= length else { continue }
                let message = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                var nameBuffer = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
                guard if_indextoname(UInt32(message.ifm_index), &nameBuffer) != nil else { continue }
                let name = String(decoding: nameBuffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) },
                                  as: UTF8.self)
                result.append(Counters(name: name, rx: message.ifm_data.ifi_ibytes, tx: message.ifm_data.ifi_obytes,
                                       isUp: (Int32(message.ifm_flags) & IFF_UP) != 0))
            }
        }
        return result
    }

    /// "en0" → "Wi-Fi", "en5" → "USB 10/100/1000 LAN", from SystemConfiguration.
    private func refreshNames(at date: Date) {
        guard date.timeIntervalSince(lastNameScan) > 30 else { return }
        lastNameScan = date
        guard let interfaces = SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] else { return }
        var names: [String: String] = [:]
        for interface in interfaces {
            guard let bsd = SCNetworkInterfaceGetBSDName(interface) as String?,
                  let display = SCNetworkInterfaceGetLocalizedDisplayName(interface) as String? else { continue }
            names[bsd] = display
        }
        displayNames = names
    }

    public func sample(into builder: inout SampleBuilder, at date: Date) {
        refreshNames(at: date)
        for counters in Self.readCounters() where counters.isUp && !Self.isHidden(counters.name) {
            let display = displayNames[counters.name] ?? counters.name
            // Ports that never moved a byte (empty Thunderbolt ports) are noise.
            if counters.rx == 0 && counters.tx == 0 { continue }

            let id = "network.\(counters.name)"
            let start = baseline[counters.name] ?? (counters.rx, counters.tx)
            baseline[counters.name] = start
            builder.add(Device(id: id, name: display, category: .network, detail: counters.name))
            if let down = meter.rate("\(id).rx", value: counters.rx, at: date) {
                builder.add(Reading(deviceID: id, key: "down", name: "Download Speed", kind: .throughput,
                                    unit: .bytesPerSecond, value: down, order: 0))
            }
            if let up = meter.rate("\(id).tx", value: counters.tx, at: date) {
                builder.add(Reading(deviceID: id, key: "up", name: "Upload Speed", kind: .throughput,
                                    unit: .bytesPerSecond, value: up, order: 1))
            }
            let downloaded = counters.rx >= start.rx ? counters.rx - start.rx : 0
            let uploaded = counters.tx >= start.tx ? counters.tx - start.tx : 0
            builder.add(Reading(deviceID: id, key: "down.session", name: "Downloaded (session)", kind: .storage,
                                unit: .bytes, value: Double(downloaded), order: 10))
            builder.add(Reading(deviceID: id, key: "up.session", name: "Uploaded (session)", kind: .storage,
                                unit: .bytes, value: Double(uploaded), order: 11))
        }
    }
}
