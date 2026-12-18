import Foundation

/// Stable device identifiers shared by providers.
///
/// Several providers contribute to the same device (the SMC adds temperatures
/// to the CPU that `CPUProvider` describes), so the ids are fixed strings.
public enum DeviceIDs {
    public static let cpu = "cpu"
    /// The primary GPU: the discrete one if there is one, otherwise the only one.
    public static let gpu = "gpu"
    public static let memory = "memory"
    /// The internal (boot) drive.
    public static let storage = "storage"
    public static let battery = "battery"
    public static let fans = "fans"
    public static let system = "system"

    public static func forCategory(_ category: DeviceCategory) -> String {
        switch category {
        case .cpu: cpu
        case .gpu: gpu
        case .memory: memory
        case .storage: storage
        case .battery: battery
        case .fans: fans
        case .system: system
        case .network: "network"
        case .volume: "volume"
        }
    }

    /// The device used when a reading arrives for an id no provider described.
    public static func fallbackDevice(for id: String) -> Device {
        switch id {
        case cpu: Device(id: id, name: "CPU", category: .cpu)
        case gpu: Device(id: id, name: "GPU", category: .gpu)
        case memory: Device(id: id, name: "Memory", category: .memory)
        case storage: Device(id: id, name: "Internal Storage", category: .storage)
        case battery: Device(id: id, name: "Battery", category: .battery)
        case fans: Device(id: id, name: "Fans", category: .fans)
        default: Device(id: id, name: "System", category: .system)
        }
    }
}
