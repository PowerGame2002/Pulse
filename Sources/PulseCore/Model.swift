import Foundation

/// What a sensor measures. Drives grouping, colouring and formatting.
public enum SensorKind: String, Codable, CaseIterable, Sendable, Comparable {
    case temperature
    case load
    case power
    case fan
    case clock
    case voltage
    case current
    case memory
    case storage
    case throughput
    case battery
    case info

    /// Display order of the type groups inside a device.
    public var order: Int { Self.allCases.firstIndex(of: self) ?? 0 }

    public static func < (lhs: SensorKind, rhs: SensorKind) -> Bool { lhs.order < rhs.order }
}

/// Physical unit of a reading. Formatting lives in `ValueFormatter`.
public enum SensorUnit: String, Codable, Sendable {
    case celsius
    case percent
    case watts
    case rpm
    case megahertz
    case volts
    case amps
    case bytes
    case bytesPerSecond
    case milliampHours
    case wattHours
    case minutes
    case count
}

/// Hardware categories, used for the overview cards and device ordering.
public enum DeviceCategory: String, Codable, CaseIterable, Sendable, Comparable {
    case cpu
    case gpu
    case memory
    case storage
    case volume
    case battery
    case fans
    case network
    case system

    public var order: Int { Self.allCases.firstIndex(of: self) ?? 0 }

    public static func < (lhs: DeviceCategory, rhs: DeviceCategory) -> Bool { lhs.order < rhs.order }

    /// SF Symbol used across the UI.
    public var symbol: String {
        switch self {
        case .cpu: "cpu"
        case .gpu: "rectangle.3.group"
        case .memory: "memorychip"
        case .storage: "internaldrive"
        case .volume: "externaldrive"
        case .battery: "battery.75percent"
        case .fans: "fan"
        case .network: "network"
        case .system: "desktopcomputer"
        }
    }
}

/// A piece of hardware that owns sensors (a CPU, a GPU, a disk, ...).
public struct Device: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public var name: String
    public var category: DeviceCategory
    /// Extra detail shown under the name (model, nominal clock, ...).
    public var detail: String?

    public init(id: String, name: String, category: DeviceCategory, detail: String? = nil) {
        self.id = id
        self.name = name
        self.category = category
        self.detail = detail
    }
}

/// One value of one sensor at one moment.
public struct Reading: Identifiable, Hashable, Sendable {
    /// Stable identifier, unique across the machine: "<device>/<key>".
    public let id: String
    public let deviceID: String
    public var name: String
    public var kind: SensorKind
    public var unit: SensorUnit
    public var value: Double
    /// Sort position inside its kind group (e.g. core index).
    public var order: Int
    /// Optional parent reading id for nested rows (e.g. a core under "Cores").
    public var parentID: String?

    public init(deviceID: String, key: String, name: String, kind: SensorKind, unit: SensorUnit,
                value: Double, order: Int = 0, parentID: String? = nil) {
        self.id = "\(deviceID)/\(key)"
        self.deviceID = deviceID
        self.name = name
        self.kind = kind
        self.unit = unit
        self.value = value
        self.order = order
        self.parentID = parentID
    }
}

/// Everything read in one sampling pass.
public struct Sample: Sendable {
    public var timestamp: Date
    public var devices: [Device]
    public var readings: [Reading]

    public init(timestamp: Date = Date(), devices: [Device] = [], readings: [Reading] = []) {
        self.timestamp = timestamp
        self.devices = devices
        self.readings = readings
    }
}

/// Collects devices and readings during a sampling pass, keeping ids unique.
public struct SampleBuilder: Sendable {
    public private(set) var devices: [Device] = []
    public private(set) var readings: [Reading] = []
    private var deviceIDs: Set<String> = []
    private var readingIDs: Set<String> = []

    public init() {}

    public mutating func add(_ device: Device) {
        guard deviceIDs.insert(device.id).inserted else { return }
        devices.append(device)
    }

    /// Adds a reading. Non-finite values are dropped so a broken sensor never
    /// poisons statistics or charts.
    public mutating func add(_ reading: Reading) {
        guard reading.value.isFinite, readingIDs.insert(reading.id).inserted else { return }
        readings.append(reading)
    }

    public func build(at date: Date = Date()) -> Sample {
        Sample(timestamp: date, devices: devices, readings: readings)
    }
}

/// A source of readings. Each provider is created and used on the sampler's
/// queue only, so implementations need no locking of their own.
public protocol SensorProvider: AnyObject {
    func sample(into builder: inout SampleBuilder, at date: Date)
}
