import Foundation

// MARK: - Black box

/// The handful of values worth keeping when the machine dies.
public enum BlackBoxChannel: String, CaseIterable, Codable, Sendable {
    case cpuTemperature
    case gpuTemperature
    case ssdTemperature
    case cpuLoad
    case gpuLoad
    case memoryLoad
    case fanSpeed
    case systemPower
    case batteryCharge

    public var unit: SensorUnit {
        switch self {
        case .cpuTemperature, .gpuTemperature, .ssdTemperature: .celsius
        case .cpuLoad, .gpuLoad, .memoryLoad, .batteryCharge: .percent
        case .fanSpeed: .rpm
        case .systemPower: .watts
        }
    }

    /// Extracts the channel's value from a sample (the hottest or highest of
    /// the matching readings), or nil if the Mac has no such sensor.
    public func value(in sample: Sample) -> Double? {
        let readings = sample.readings
        func maximum(_ filter: (Reading) -> Bool) -> Double? { readings.filter(filter).map(\.value).max() }
        switch self {
        case .cpuTemperature:
            // The per-core summary when there is one: some die sensors run
            // several degrees above the cores and would skew the rules.
            let summary = ["cores", "pcores"].lazy
                .compactMap { key in readings.first { $0.id == "\(DeviceIDs.cpu)/\(key)" } }.first
            return summary?.value ?? maximum { $0.deviceID == DeviceIDs.cpu && $0.kind == .temperature }
        case .gpuTemperature:
            return maximum { $0.deviceID.hasPrefix(DeviceIDs.gpu) && $0.kind == .temperature }
        case .ssdTemperature:
            return maximum { $0.deviceID.hasPrefix(DeviceIDs.storage) && $0.kind == .temperature }
        case .cpuLoad:
            return readings.first { $0.id == "\(DeviceIDs.cpu)/load.total" }?.value
        case .gpuLoad:
            return maximum { $0.deviceID.hasPrefix(DeviceIDs.gpu) && $0.kind == .load && $0.id.hasSuffix("/load") }
        case .memoryLoad:
            return readings.first { $0.id == "\(DeviceIDs.memory)/load" }?.value
        case .fanSpeed:
            return maximum { $0.kind == .fan && $0.parentID == nil }
        case .systemPower:
            return readings.first { $0.id == "\(DeviceIDs.system)/smc.PSTR" }?.value
        case .batteryCharge:
            return readings.first { $0.id == "\(DeviceIDs.battery)/charge" }?.value
        }
    }
}

/// One row of the black box.
public struct BlackBoxRow: Equatable, Sendable {
    public var time: Date
    public var values: [BlackBoxChannel: Double]

    public init(time: Date, values: [BlackBoxChannel: Double]) {
        self.time = time
        self.values = values
    }
}

/// Encodes and decodes the black box CSV.
public enum BlackBoxFile {
    public static var header: String {
        "time," + BlackBoxChannel.allCases.map(\.rawValue).joined(separator: ",")
    }

    public static func encode(_ rows: [BlackBoxRow]) -> String {
        ([header] + rows.map(line)).joined(separator: "\n") + "\n"
    }

    /// One CSV line. Called for every sample, so it avoids `String(format:)`
    /// and `Locale`, which dominated the app's CPU time when re-run for the
    /// whole ten-minute window every flush.
    public static func line(_ row: BlackBoxRow) -> String {
        var line = String(Int(row.time.timeIntervalSince1970.rounded()))
        for channel in BlackBoxChannel.allCases {
            line += ","
            if let value = row.values[channel], value.isFinite { line += twoDecimals(value) }
        }
        return line
    }

    /// "12.30" style, always a dot, two decimals.
    static func twoDecimals(_ value: Double) -> String {
        let hundredths = Int((abs(value) * 100).rounded())
        let fraction = hundredths % 100
        return (value < 0 && hundredths > 0 ? "-" : "") + String(hundredths / 100)
            + (fraction < 10 ? ".0" : ".") + String(fraction)
    }

    public static func decode(_ text: String) -> [BlackBoxRow] {
        var lines = text.split(whereSeparator: \.isNewline)
        guard !lines.isEmpty else { return [] }
        let header = lines.removeFirst().split(separator: ",", omittingEmptySubsequences: false).map(String.init)
        guard header.first == "time" else { return [] }
        let channels = header.dropFirst().map { BlackBoxChannel(rawValue: $0) }
        return lines.compactMap { line in
            let fields = line.split(separator: ",", omittingEmptySubsequences: false)
            guard let seconds = fields.first.flatMap({ Double($0) }) else { return nil }
            var values: [BlackBoxChannel: Double] = [:]
            for (channel, field) in zip(channels, fields.dropFirst()) {
                if let channel, let value = Double(field) { values[channel] = value }
            }
            return BlackBoxRow(time: Date(timeIntervalSince1970: seconds), values: values)
        }
    }
}

/// Keeps the last ten minutes of key values and flushes them to disk every
/// few seconds, so they survive a kernel panic or a power cut.
///
/// A marker file says "a session is running"; it is removed on a clean quit.
/// If it is still there at launch *and the Mac has booted since*, the machine
/// went down while Pulse was recording (panic, power loss, forced power-off),
/// and the black box is preserved under `incidents/`. If the Mac did not
/// reboot, only Pulse itself was killed, which is not a hardware incident.
public final class BlackBoxRecorder: @unchecked Sendable {
    public static let window: TimeInterval = 600
    public let directory: URL
    private let queue = DispatchQueue(label: "app.pulse.blackbox", qos: .utility)
    private var rows: [BlackBoxRow] = []
    /// The CSV line of each row, encoded once when the row arrives.
    private var lines: [String] = []
    private var lastFlush = Date.distantPast

    private var fileURL: URL { directory.appendingPathComponent("blackbox.csv") }
    private var markerURL: URL { directory.appendingPathComponent("session.running") }
    public var incidentsDirectory: URL { directory.appendingPathComponent("incidents", isDirectory: true) }

    public init(directory: URL) {
        self.directory = directory
    }

    /// Call once at launch. Returns the preserved black box if the previous
    /// session did not end cleanly.
    @discardableResult
    public func beginSession(now: Date = Date(), bootTime: Date? = SystemInfo.bootTime) -> URL? {
        let manager = FileManager.default
        try? manager.createDirectory(at: incidentsDirectory, withIntermediateDirectories: true)
        var preserved: URL?
        if manager.fileExists(atPath: markerURL.path), manager.fileExists(atPath: fileURL.path),
           let modified = try? manager.attributesOfItem(atPath: fileURL.path)[.modificationDate] as? Date,
           let bootTime, bootTime > modified {
            let target = incidentsDirectory.appendingPathComponent(
                "blackbox-\(Int(modified.timeIntervalSince1970)).csv")
            try? manager.removeItem(at: target)
            if (try? manager.moveItem(at: fileURL, to: target)) != nil { preserved = target }
        }
        manager.createFile(atPath: markerURL.path, contents: Data("\(now.timeIntervalSince1970)".utf8))
        pruneIncidents(olderThan: now.addingTimeInterval(-30 * 86_400))
        return preserved
    }

    /// Call on a clean quit.
    public func endSession() {
        queue.sync {
            flush()
            try? FileManager.default.removeItem(at: markerURL)
        }
    }

    /// Writes pending rows now (used by tests and before risky operations).
    public func flushNow() {
        queue.sync { flush() }
    }

    public func record(_ sample: Sample) {
        var values: [BlackBoxChannel: Double] = [:]
        for channel in BlackBoxChannel.allCases {
            if let value = channel.value(in: sample) { values[channel] = value }
        }
        let row = BlackBoxRow(time: sample.timestamp, values: values)
        queue.async { [self] in
            rows.append(row)
            lines.append(BlackBoxFile.line(row))
            let cutoff = row.time.addingTimeInterval(-Self.window)
            if let first = rows.first, first.time < cutoff {
                let drop = rows.firstIndex { $0.time >= cutoff } ?? rows.count
                rows.removeFirst(drop)
                lines.removeFirst(drop)
            }
            if row.time.timeIntervalSince(lastFlush) >= 3 {
                flush()
                lastFlush = row.time
            }
        }
    }

    private func flush() {
        guard !rows.isEmpty else { return }
        let data = Data((BlackBoxFile.header + "\n" + lines.joined(separator: "\n") + "\n").utf8)
        // Atomic write: a crash mid-write leaves the previous file intact.
        try? data.write(to: fileURL, options: .atomic)
    }

    /// Preserved black boxes, newest first.
    public func preservedBlackBoxes() -> [(end: Date, url: URL)] {
        let files = (try? FileManager.default.contentsOfDirectory(at: incidentsDirectory,
                                                                  includingPropertiesForKeys: nil)) ?? []
        return files.compactMap { url in
            let name = url.deletingPathExtension().lastPathComponent
            guard name.hasPrefix("blackbox-"), let seconds = Double(name.dropFirst("blackbox-".count)) else {
                return nil
            }
            return (Date(timeIntervalSince1970: seconds), url)
        }
        .sorted { $0.end > $1.end }
    }

    private func pruneIncidents(olderThan date: Date) {
        for box in preservedBlackBoxes() where box.end < date {
            try? FileManager.default.removeItem(at: box.url)
        }
    }
}

// MARK: - Diagnostic reports

/// A crash or panic report written by macOS.
public struct DiagnosticReport: Identifiable, Hashable, Sendable {
    public enum Kind: String, Sendable {
        case kernelPanic
        case appCrash
    }

    public var id: URL { url }
    public let url: URL
    public let kind: Kind
    public let date: Date
    /// The crashed process, or "Kernel" for a panic.
    public let process: String
    /// Short extra detail (exception type, panic string), if found.
    public let summary: String?
}

public enum DiagnosticReportScanner {
    public static var defaultDirectories: [URL] {
        [URL(fileURLWithPath: "/Library/Logs/DiagnosticReports"),
         FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/DiagnosticReports")]
    }

    /// Reports newer than `since`, newest first.
    public static func scan(directories: [URL] = defaultDirectories, since: Date) -> [DiagnosticReport] {
        var reports: [DiagnosticReport] = []
        let manager = FileManager.default
        for directory in directories {
            guard let files = try? manager.contentsOfDirectory(at: directory,
                                                               includingPropertiesForKeys: [.contentModificationDateKey],
                                                               options: [.skipsHiddenFiles]) else { continue }
            for url in files where ["ips", "panic"].contains(url.pathExtension) {
                let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?
                    .contentModificationDate ?? .distantPast
                guard modified >= since, let report = parse(url, modified: modified) else { continue }
                reports.append(report)
            }
        }
        return reports.sorted { $0.date > $1.date }
    }

    /// Reads only the beginning of the file: .ips reports start with a
    /// one-line JSON header that names the report type.
    static func parse(_ url: URL, modified: Date) -> DiagnosticReport? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        let head = String(decoding: (try? handle.read(upToCount: 16_384)) ?? Data(), as: UTF8.self)
        return parse(head: head, url: url, modified: modified)
    }

    public static func parse(head: String, url: URL, modified: Date) -> DiagnosticReport? {
        if url.pathExtension == "panic" {
            return DiagnosticReport(url: url, kind: .kernelPanic, date: modified, process: "Kernel",
                                    summary: panicString(in: head))
        }
        let firstLine = head.split(separator: "\n", maxSplits: 1).first.map(String.init) ?? ""
        guard let data = firstLine.data(using: .utf8),
              let header = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let bugType = (header["bug_type"] as? String) ?? (header["bug_type"] as? NSNumber)?.stringValue ?? ""
        let date = (header["timestamp"] as? String).flatMap(parseTimestamp) ?? modified
        switch bugType {
        case "210", "110":
            return DiagnosticReport(url: url, kind: .kernelPanic, date: date, process: "Kernel",
                                    summary: panicString(in: head))
        case "309", "109":
            let process = (header["app_name"] as? String) ?? (header["name"] as? String) ?? "Unknown app"
            return DiagnosticReport(url: url, kind: .appCrash, date: date, process: process,
                                    summary: exceptionType(in: head))
        default:
            return nil
        }
    }

    /// "2026-12-18 10:41:07.00 +0100"
    static func parseTimestamp(_ text: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        for format in ["yyyy-MM-dd HH:mm:ss.SS Z", "yyyy-MM-dd HH:mm:ss Z"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: text) { return date }
        }
        return nil
    }

    static func panicString(in text: String) -> String? {
        guard let range = text.range(of: "panic(") else { return nil }
        let line = text[range.lowerBound...].prefix { $0 != "\n" && $0 != "\\" }
        return String(line.prefix(160))
    }

    static func exceptionType(in text: String) -> String? {
        guard let range = text.range(of: "\"type\":\"") else { return nil }
        let value = text[range.upperBound...].prefix { $0 != "\"" }
        return value.isEmpty ? nil : String(value)
    }
}

// MARK: - Cause analysis

/// Rules that turn the last minutes of sensor data into plausible causes.
public enum CauseAnalyzer {
    public enum Cause: String, CaseIterable, Sendable {
        case cpuOverheat
        case gpuOverheat
        case ssdOverheat
        case fanStopped
        case memoryFull
        case batteryEmpty
        case heavyLoad
        case idle
    }

    public struct Summary: Equatable, Sendable {
        public var last: [BlackBoxChannel: Double]
        public var peak: [BlackBoxChannel: Double]
        public var causes: [Cause]
    }

    /// Looks at the last five minutes of the black box.
    public static func analyze(_ rows: [BlackBoxRow]) -> Summary? {
        guard let end = rows.last?.time else { return nil }
        let window = rows.filter { $0.time >= end.addingTimeInterval(-300) }
        var last: [BlackBoxChannel: Double] = [:]
        var peak: [BlackBoxChannel: Double] = [:]
        for channel in BlackBoxChannel.allCases {
            let values = window.compactMap { $0.values[channel] }
            if let lastValue = rows.last?.values[channel] { last[channel] = lastValue }
            if let maximum = values.max() { peak[channel] = maximum }
        }
        var causes: [Cause] = []
        if (peak[.cpuTemperature] ?? 0) >= 95 { causes.append(.cpuOverheat) }
        if (peak[.gpuTemperature] ?? 0) >= 88 { causes.append(.gpuOverheat) }
        if (peak[.ssdTemperature] ?? 0) >= 72 { causes.append(.ssdOverheat) }
        if let fan = last[.fanSpeed], fan < 100, (last[.cpuTemperature] ?? 0) >= 75 { causes.append(.fanStopped) }
        if (peak[.memoryLoad] ?? 0) >= 95 { causes.append(.memoryFull) }
        if let charge = last[.batteryCharge], charge <= 3 { causes.append(.batteryEmpty) }
        let averageLoad = window.compactMap { $0.values[.cpuLoad] }.average
        if let averageLoad {
            if averageLoad >= 80 { causes.append(.heavyLoad) } else if averageLoad < 10 { causes.append(.idle) }
        }
        return Summary(last: last, peak: peak, causes: causes)
    }
}

extension Array where Element == Double {
    var average: Double? { isEmpty ? nil : reduce(0, +) / Double(count) }
}
