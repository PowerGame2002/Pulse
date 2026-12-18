import Foundation
import IOKit

/// Disk throughput (per physical drive) and volume usage (per mounted volume).
public final class StorageProvider: SensorProvider {
    private var meter = RateMeter()
    private var lastVolumeScan = Date.distantPast
    private var volumes: [URL] = []

    public init() {}

    // MARK: Physical drives

    struct Drive: Equatable {
        var deviceID: String
        let name: String
        let bsdName: String
        let isInternal: Bool
        let bytesRead: UInt64
        let bytesWritten: UInt64
    }

    /// Gives every drive a stable device id. Exactly one drive, the first
    /// internal one, gets the fixed storage id: the SMC SSD temperature
    /// belongs to it. The rest are keyed by BSD name.
    static func assignIDs(_ drives: [Drive]) -> [Drive] {
        var primaryTaken = false
        return drives.sorted { $0.isInternal && !$1.isInternal }.map { drive in
            var drive = drive
            if drive.isInternal && !primaryTaken {
                primaryTaken = true
                drive.deviceID = DeviceIDs.storage
            } else {
                drive.deviceID = "storage.\(drive.bsdName)"
            }
            return drive
        }
    }

    private func readDrives() -> [Drive] {
        var drives: [Drive] = []
        IORegistry.forEachService(matching: "IOBlockStorageDriver") { entry in
            guard let stats = IORegistry.property("Statistics", of: entry) as? [String: Any],
                  let read = (stats["Bytes (Read)"] as? NSNumber)?.uint64Value,
                  let written = (stats["Bytes (Write)"] as? NSNumber)?.uint64Value else { return }
            let characteristics = IORegistry.searchParents("Device Characteristics", from: entry) as? [String: Any]
            let protocolInfo = IORegistry.searchParents("Protocol Characteristics", from: entry) as? [String: Any]
            // Disk images and RAM disks have no product name and are skipped.
            guard let product = (characteristics?["Product Name"] as? String)?
                    .trimmingCharacters(in: .whitespaces),
                  !product.isEmpty, product != "Disk Image" else { return }
            // Empty card readers and optical drives never moved a byte.
            guard read > 0 || written > 0 else { return }
            let isInternal = (protocolInfo?["Physical Interconnect Location"] as? String) == "Internal"
            let bsd = IORegistry.string(from: IORegistry.searchChildren("BSD Name", from: entry)) ?? product
            drives.append(Drive(deviceID: "", name: product, bsdName: bsd, isInternal: isInternal,
                                bytesRead: read, bytesWritten: written))
        }
        return Self.assignIDs(drives)
    }

    // MARK: Volumes

    private func refreshVolumesIfNeeded(at date: Date) {
        guard date.timeIntervalSince(lastVolumeScan) > 10 else { return }
        lastVolumeScan = date
        let keys: [URLResourceKey] = [.volumeIsLocalKey, .volumeIsBrowsableKey]
        volumes = (FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys,
                                                         options: [.skipHiddenVolumes]) ?? [])
            .filter { url in
                let values = try? url.resourceValues(forKeys: Set(keys))
                return values?.volumeIsLocal == true && values?.volumeIsBrowsable == true
            }
    }

    // MARK: Sampling

    public func sample(into builder: inout SampleBuilder, at date: Date) {
        for drive in readDrives() {
            builder.add(Device(id: drive.deviceID, name: drive.name, category: .storage,
                               detail: drive.isInternal ? "Internal" : "External"))
            let readKey = "\(drive.deviceID).read"
            let writeKey = "\(drive.deviceID).write"
            if let read = meter.rate(readKey, value: drive.bytesRead, at: date) {
                builder.add(Reading(deviceID: drive.deviceID, key: "read", name: "Read Speed",
                                    kind: .throughput, unit: .bytesPerSecond, value: read, order: 0))
            }
            if let write = meter.rate(writeKey, value: drive.bytesWritten, at: date) {
                builder.add(Reading(deviceID: drive.deviceID, key: "write", name: "Write Speed",
                                    kind: .throughput, unit: .bytesPerSecond, value: write, order: 1))
            }
            builder.add(Reading(deviceID: drive.deviceID, key: "read.total", name: "Data Read", kind: .storage,
                                unit: .bytes, value: Double(drive.bytesRead), order: 10))
            builder.add(Reading(deviceID: drive.deviceID, key: "write.total", name: "Data Written",
                                kind: .storage, unit: .bytes, value: Double(drive.bytesWritten), order: 11))
        }

        refreshVolumesIfNeeded(at: date)
        for url in volumes {
            addVolume(url, into: &builder)
        }
    }

    private func addVolume(_ url: URL, into builder: inout SampleBuilder) {
        let keys: Set<URLResourceKey> = [.volumeNameKey, .volumeTotalCapacityKey,
                                         .volumeAvailableCapacityForImportantUsageKey,
                                         .volumeAvailableCapacityKey, .volumeIsRootFileSystemKey]
        guard let values = try? url.resourceValues(forKeys: keys),
              let total = values.volumeTotalCapacity, total > 0 else { return }
        // "Important usage" includes purgeable space, like Finder shows it.
        let important = values.volumeAvailableCapacityForImportantUsage.map { Double($0) }
        let available = important ?? Double(values.volumeAvailableCapacity ?? 0)
        let free = min(max(available, 0), Double(total))
        let used = Double(total) - free
        let isRoot = values.volumeIsRootFileSystem == true
        let name = values.volumeName ?? url.lastPathComponent
        let id = isRoot ? "volume.root" : "volume.\(url.path)"
        builder.add(Device(id: id, name: name, category: .volume, detail: isRoot ? "System volume" : url.path))
        builder.add(Reading(deviceID: id, key: "load", name: "Space Used", kind: .load, unit: .percent,
                            value: used / Double(total) * 100, order: 0))
        builder.add(Reading(deviceID: id, key: "used", name: "Used", kind: .storage, unit: .bytes,
                            value: used, order: 0))
        builder.add(Reading(deviceID: id, key: "free", name: "Free", kind: .storage, unit: .bytes,
                            value: free, order: 1))
        builder.add(Reading(deviceID: id, key: "total", name: "Capacity", kind: .storage, unit: .bytes,
                            value: Double(total), order: 2))
    }
}
