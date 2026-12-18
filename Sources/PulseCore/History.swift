import Foundation

/// A fixed-capacity buffer that overwrites its oldest element.
public struct RingBuffer<Element>: Sequence {
    private var storage: [Element?]
    private var head = 0
    public private(set) var count = 0

    public var capacity: Int { storage.count }

    public init(capacity: Int) {
        precondition(capacity > 0, "RingBuffer capacity must be positive")
        storage = Array(repeating: nil, count: capacity)
    }

    public mutating func append(_ element: Element) {
        storage[(head + count) % capacity] = element
        if count < capacity {
            count += 1
        } else {
            head = (head + 1) % capacity
        }
    }

    public var last: Element? {
        count == 0 ? nil : storage[(head + count - 1) % capacity]
    }

    public mutating func removeAll() {
        storage = Array(repeating: nil, count: capacity)
        head = 0
        count = 0
    }

    /// Elements from oldest to newest.
    public func makeIterator() -> AnyIterator<Element> {
        var index = 0
        return AnyIterator {
            guard index < count else { return nil }
            defer { index += 1 }
            return storage[(head + index) % capacity]
        }
    }
}

/// One point of a sensor's history.
public struct HistoryPoint: Hashable, Sendable {
    public let time: Date
    public let value: Double

    public init(time: Date, value: Double) {
        self.time = time
        self.value = value
    }
}

/// Running minimum, maximum and average since start (or the last reset).
public struct RunningStats: Equatable, Sendable {
    public private(set) var minimum: Double = .infinity
    public private(set) var maximum: Double = -.infinity
    private var sum: Double = 0
    public private(set) var count: Int = 0

    public init() {}

    public var average: Double? { count == 0 ? nil : sum / Double(count) }
    public var min: Double? { count == 0 ? nil : minimum }
    public var max: Double? { count == 0 ? nil : maximum }

    public mutating func add(_ value: Double) {
        guard value.isFinite else { return }
        minimum = Swift.min(minimum, value)
        maximum = Swift.max(maximum, value)
        sum += value
        count += 1
    }
}
