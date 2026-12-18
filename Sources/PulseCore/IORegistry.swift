import Foundation
import IOKit

/// Small helpers around the IOKit registry.
enum IORegistry {
    /// Calls `body` for every service matching `className`, releasing each.
    static func forEachService(matching className: String, _ body: (io_registry_entry_t) -> Void) {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(className), &iterator)
                == KERN_SUCCESS else { return }
        defer { IOObjectRelease(iterator) }
        while case let service = IOIteratorNext(iterator), service != 0 {
            body(service)
            IOObjectRelease(service)
        }
    }

    static func properties(of entry: io_registry_entry_t) -> [String: Any] {
        var unmanaged: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(entry, &unmanaged, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let dictionary = unmanaged?.takeRetainedValue() as? [String: Any] else { return [:] }
        return dictionary
    }

    static func property(_ key: String, of entry: io_registry_entry_t) -> Any? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }

    /// Looks the key up on the entry, then on its ancestors.
    static func searchParents(_ key: String, from entry: io_registry_entry_t) -> Any? {
        IORegistryEntrySearchCFProperty(entry, kIOServicePlane, key as CFString, kCFAllocatorDefault,
                                        IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents))
    }

    /// Looks the key up on the entry's descendants.
    static func searchChildren(_ key: String, from entry: io_registry_entry_t) -> Any? {
        IORegistryEntrySearchCFProperty(entry, kIOServicePlane, key as CFString, kCFAllocatorDefault,
                                        IOOptionBits(kIORegistryIterateRecursively))
    }

    /// IOKit stores many strings as NUL-terminated data.
    static func string(from value: Any?) -> String? {
        if let string = value as? String { return string.trimmingCharacters(in: .whitespacesAndNewlines) }
        if let data = value as? Data {
            let bytes = data.prefix { $0 != 0 }
            let string = String(decoding: bytes, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            return string.isEmpty ? nil : string
        }
        return nil
    }

    static func number(from value: Any?) -> Double? {
        (value as? NSNumber)?.doubleValue
    }

    static func registryID(of entry: io_registry_entry_t) -> UInt64 {
        var id: UInt64 = 0
        IORegistryEntryGetRegistryEntryID(entry, &id)
        return id
    }
}

/// Turns ever-growing counters (bytes transferred) into per-second rates.
public struct RateMeter: Sendable {
    private var last: [String: (value: UInt64, time: Date)] = [:]

    public init() {}

    /// Returns the rate since the previous call for `key`, or nil on the first
    /// call, after a counter reset, or if the interval is too short to trust.
    public mutating func rate(_ key: String, value: UInt64, at time: Date) -> Double? {
        defer { last[key] = (value, time) }
        guard let previous = last[key] else { return nil }
        let interval = time.timeIntervalSince(previous.time)
        guard interval >= 0.2, value >= previous.value else { return nil }
        return Double(value - previous.value) / interval
    }
}
