import Foundation
import IOKit

/// GPU load and memory from the IOAccelerator performance statistics.
public final class GPUProvider: SensorProvider {
    private struct GPU {
        let registryID: UInt64
        let deviceID: String
        let device: Device
    }

    private var gpus: [GPU] = []

    public init() {
        discover()
    }

    private func discover() {
        struct Found {
            let registryID: UInt64
            let name: String
            let integrated: Bool
            let vram: Double?
        }
        var found: [Found] = []
        IORegistry.forEachService(matching: "IOAccelerator") { entry in
            let name = IORegistry.string(from: IORegistry.property("model", of: entry))
                ?? IORegistry.string(from: IORegistry.searchParents("model", from: entry))
                ?? "GPU"
            let vendorData = IORegistry.searchParents("vendor-id", from: entry) as? Data
            let vendor = vendorData.map { data in data.prefix(2).reversed().reduce(0) { ($0 << 8) | Int($1) } }
            // Intel (0x8086) graphics and Apple silicon GPUs share system memory.
            let integrated = SystemInfo.isAppleSilicon || vendor == 0x8086
            let vramMB = IORegistry.number(from: IORegistry.searchParents("VRAM,totalMB", from: entry))
            found.append(Found(registryID: IORegistry.registryID(of: entry), name: name,
                               integrated: integrated, vram: vramMB))
        }
        // The primary device id goes to the discrete GPU, where the SMC GPU
        // temperatures belong.
        let ordered = found.sorted { !$0.integrated && $1.integrated }
        gpus = ordered.enumerated().map { index, gpu in
            let id = index == 0 ? DeviceIDs.gpu : "\(DeviceIDs.gpu).\(index)"
            var detail = gpu.integrated ? "Integrated" : "Discrete"
            if let vram = gpu.vram, vram > 0 {
                detail += vram >= 1024 ? String(format: " · %.0f GB VRAM", vram / 1024)
                                       : String(format: " · %.0f MB VRAM", vram)
            }
            return GPU(registryID: gpu.registryID, deviceID: id,
                       device: Device(id: id, name: gpu.name, category: .gpu, detail: detail))
        }
    }

    public func sample(into builder: inout SampleBuilder, at date: Date) {
        var statistics: [UInt64: [String: Any]] = [:]
        IORegistry.forEachService(matching: "IOAccelerator") { entry in
            if let stats = IORegistry.property("PerformanceStatistics", of: entry) as? [String: Any] {
                statistics[IORegistry.registryID(of: entry)] = stats
            }
        }
        for gpu in gpus {
            builder.add(gpu.device)
            guard let stats = statistics[gpu.registryID] else { continue }
            add(stats, for: gpu.deviceID, into: &builder)
        }
    }

    private func add(_ stats: [String: Any], for id: String, into builder: inout SampleBuilder) {
        func number(_ keys: String...) -> Double? {
            for key in keys {
                if let value = (stats[key] as? NSNumber)?.doubleValue { return value }
            }
            return nil
        }
        if let load = number("Device Utilization %", "GPU Activity(%)") {
            builder.add(Reading(deviceID: id, key: "load", name: "GPU Total", kind: .load, unit: .percent,
                                value: load.clamped(to: 0...100), order: 0))
        }
        if let renderer = number("Renderer Utilization %") {
            builder.add(Reading(deviceID: id, key: "load.renderer", name: "Renderer", kind: .load,
                                unit: .percent, value: renderer.clamped(to: 0...100), order: 1))
        }
        if let tiler = number("Tiler Utilization %") {
            builder.add(Reading(deviceID: id, key: "load.tiler", name: "Tiler", kind: .load, unit: .percent,
                                value: tiler.clamped(to: 0...100), order: 2))
        }
        if let temperature = number("Temperature(C)"), SMCCatalog.plausibleTemperature.contains(temperature) {
            builder.add(Reading(deviceID: id, key: "temp", name: "GPU", kind: .temperature, unit: .celsius,
                                value: temperature, order: 0))
        }
        if let fan = number("Fan Speed(RPM)"), fan > 0 {
            builder.add(Reading(deviceID: id, key: "fan", name: "GPU Fan", kind: .fan, unit: .rpm,
                                value: fan, order: 0))
        }
        if let power = number("Total Power(W)"), power > 0 {
            builder.add(Reading(deviceID: id, key: "power", name: "GPU", kind: .power, unit: .watts,
                                value: power, order: 0))
        }
        if let used = number("In use system memory", "vramUsedBytes") {
            builder.add(Reading(deviceID: id, key: "memory.used", name: "Memory Used", kind: .memory,
                                unit: .bytes, value: used, order: 0))
        }
        if let allocated = number("Alloc system memory") {
            builder.add(Reading(deviceID: id, key: "memory.allocated", name: "Memory Allocated", kind: .memory,
                                unit: .bytes, value: allocated, order: 1))
        }
    }
}
