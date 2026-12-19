import Foundation
import Observation

/// The live state the UI renders: latest readings, statistics and history.
@MainActor
@Observable
public final class SensorStore {
    /// 15 minutes at one sample per second.
    public static let historyCapacity = 900

    public private(set) var devices: [Device] = []
    public private(set) var readings: [String: Reading] = [:]
    public private(set) var lastUpdate: Date?
    /// Bumped on every sample; cheap for views that only need "something changed".
    public private(set) var generation = 0

    @ObservationIgnored private var stats: [String: RunningStats] = [:]
    @ObservationIgnored private var histories: [String: RingBuffer<HistoryPoint>] = [:]
    @ObservationIgnored private var deviceOrder: [String: Int] = [:]
    @ObservationIgnored private var liveValues: [String: Double] = [:]
    @ObservationIgnored private var liveObservers: [String: [ObjectIdentifier: (Double) -> Void]] = [:]

    public init() {}

    public func apply(_ sample: Sample) {
        for device in sample.devices where deviceOrder[device.id] == nil {
            deviceOrder[device.id] = deviceOrder.count
        }
        let sorted = sample.devices.sorted { lhs, rhs in
            if lhs.category != rhs.category { return lhs.category < rhs.category }
            return (deviceOrder[lhs.id] ?? 0) < (deviceOrder[rhs.id] ?? 0)
        }
        // Assigning an equal array still notifies every observer (the
        // sidebar list among them): only publish a real change.
        if sorted != devices { devices = sorted }
        var latest: [String: Reading] = [:]
        latest.reserveCapacity(sample.readings.count)
        for reading in sample.readings {
            latest[reading.id] = reading
            stats[reading.id, default: RunningStats()].add(reading.value)
            histories[reading.id, default: RingBuffer(capacity: Self.historyCapacity)]
                .append(HistoryPoint(time: sample.timestamp, value: reading.value))
        }
        readings = latest
        for reading in sample.readings { liveValues[reading.id] = reading.value }
        lastUpdate = sample.timestamp
        generation &+= 1
    }

    // MARK: Live values

    /// A live pass: updates the values that `observeLive` subscribers show,
    /// without touching anything SwiftUI observes (no view rebuilds).
    public func applyLive(_ sample: Sample) {
        for reading in sample.readings {
            guard liveValues[reading.id] != reading.value else { continue }
            liveValues[reading.id] = reading.value
            liveObservers[reading.id]?.values.forEach { $0(reading.value) }
        }
    }

    /// Calls `handler` with each new live value of a reading.
    public func observeLive(_ id: String, owner: AnyObject, handler: @escaping (Double) -> Void) {
        liveObservers[id, default: [:]][ObjectIdentifier(owner)] = handler
    }

    public func stopObservingLive(owner: AnyObject) {
        let key = ObjectIdentifier(owner)
        for id in liveObservers.keys { liveObservers[id]?[key] = nil }
    }

    // MARK: Queries

    public func reading(_ id: String) -> Reading? { readings[id] }

    public func device(_ id: String) -> Device? { devices.first { $0.id == id } }

    public func stats(for id: String) -> RunningStats { stats[id] ?? RunningStats() }

    public func history(for id: String, last seconds: TimeInterval? = nil) -> [HistoryPoint] {
        guard let buffer = histories[id] else { return [] }
        guard let seconds, let newest = buffer.last?.time else { return Array(buffer) }
        let cutoff = newest.addingTimeInterval(-seconds)
        return buffer.filter { $0.time >= cutoff }
    }

    /// Readings of a device, sorted by type group then position.
    public func readings(of deviceID: String) -> [Reading] {
        readings.values
            .filter { $0.deviceID == deviceID }
            .sorted { ($0.kind, $0.order, $0.name) < ($1.kind, $1.order, $1.name) }
    }

    public func devices(in category: DeviceCategory) -> [Device] {
        devices.filter { $0.category == category }
    }

    /// Clears min/max/average (history is kept).
    public func resetStatistics() {
        stats.removeAll()
        generation &+= 1
    }
}
