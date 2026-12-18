import Foundation

/// Writes every sample to a CSV file that opens cleanly in Excel and Numbers.
///
/// The column set is fixed by the first sample; sensors that appear later are
/// left out rather than shifting columns mid-file.
public final class CSVLogger {
    public let url: URL
    private let handle: FileHandle
    private var columns: [String] = []
    private let timestampFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = .current
        return formatter
    }()

    public init(directory: URL, date: Date = Date()) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        url = directory.appendingPathComponent("pulse-\(formatter.string(from: date)).csv")
        guard FileManager.default.createFile(atPath: url.path, contents: nil) else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: url.path])
        }
        handle = try FileHandle(forWritingTo: url)
    }

    deinit {
        try? handle.close()
    }

    public func write(_ sample: Sample, devices: [String: Device]) throws {
        if columns.isEmpty {
            columns = sample.readings
                .sorted { ($0.deviceID, $0.kind, $0.order) < ($1.deviceID, $1.kind, $1.order) }
                .map(\.id)
            let names = Dictionary(uniqueKeysWithValues: sample.readings.map { ($0.id, $0) })
            let header = ["Time"] + columns.map { id -> String in
                guard let reading = names[id] else { return id }
                let device = devices[reading.deviceID]?.name ?? reading.deviceID
                return "\(device) - \(reading.name) [\(Self.unitLabel(reading.unit))]"
            }
            // UTF-8 BOM so Excel detects the encoding.
            try append("\u{FEFF}" + header.map(Self.escape).joined(separator: ",") + "\r\n")
        }
        let values = Dictionary(uniqueKeysWithValues: sample.readings.map { ($0.id, $0.value) })
        let row = [timestampFormatter.string(from: sample.timestamp)] + columns.map { id in
            values[id].map { String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), $0) } ?? ""
        }
        try append(row.joined(separator: ",") + "\r\n")
    }

    private func append(_ text: String) throws {
        try handle.write(contentsOf: Data(text.utf8))
    }

    static func escape(_ field: String) -> String {
        guard field.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) else { return field }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    static func unitLabel(_ unit: SensorUnit) -> String {
        switch unit {
        case .celsius: "°C"
        case .percent: "%"
        case .watts: "W"
        case .rpm: "RPM"
        case .megahertz: "MHz"
        case .volts: "V"
        case .amps: "A"
        case .bytes: "B"
        case .bytesPerSecond: "B/s"
        case .milliampHours: "mAh"
        case .wattHours: "Wh"
        case .minutes: "min"
        case .count: "count"
        }
    }
}
