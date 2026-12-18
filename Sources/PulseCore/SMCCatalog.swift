import Foundation

/// Names and placement of well-known SMC keys.
///
/// The SMC key space is undocumented. This table covers the keys that are
/// stable across Intel Macs; unknown temperature keys are still shown, under
/// their raw key, so nothing the machine reports is hidden.
public enum SMCCatalog {
    public struct Entry: Sendable {
        public let name: String
        public let category: DeviceCategory
        public let order: Int
    }

    /// Temperature keys (°C).
    public static let temperatures: [String: Entry] = {
        var table: [String: Entry] = [
            "TC0P": Entry(name: "CPU Proximity", category: .cpu, order: 10),
            "TC0D": Entry(name: "CPU Die", category: .cpu, order: 1),
            "TC0E": Entry(name: "CPU Die (filtered)", category: .cpu, order: 2),
            "TC0F": Entry(name: "CPU Die (filtered 2)", category: .cpu, order: 3),
            "TC0H": Entry(name: "CPU Heatsink", category: .cpu, order: 11),
            "TCXC": Entry(name: "CPU PECI", category: .cpu, order: 4),
            "TCSA": Entry(name: "CPU System Agent", category: .cpu, order: 5),
            "TCGC": Entry(name: "CPU Graphics (iGPU)", category: .cpu, order: 6),
            "TG0D": Entry(name: "GPU Die", category: .gpu, order: 1),
            "TG0P": Entry(name: "GPU Proximity", category: .gpu, order: 2),
            "TG0H": Entry(name: "GPU Heatsink", category: .gpu, order: 3),
            "TG1D": Entry(name: "GPU Die 2", category: .gpu, order: 5),
            "TG1F": Entry(name: "GPU Die 2 (filtered)", category: .gpu, order: 6),
            "TG1d": Entry(name: "GPU Diode", category: .gpu, order: 7),
            "TGDD": Entry(name: "GPU Die (discrete)", category: .gpu, order: 4),
            "TM0P": Entry(name: "Memory Proximity", category: .memory, order: 1),
            "TM0S": Entry(name: "Memory Slot", category: .memory, order: 2),
            "TB0T": Entry(name: "Battery", category: .battery, order: 1),
            "TB1T": Entry(name: "Battery Cell 1", category: .battery, order: 2),
            "TB2T": Entry(name: "Battery Cell 2", category: .battery, order: 3),
            "TH0A": Entry(name: "SSD A", category: .storage, order: 1),
            "TH0B": Entry(name: "SSD B", category: .storage, order: 2),
            "TH0C": Entry(name: "SSD C", category: .storage, order: 3),
            "TH0F": Entry(name: "SSD", category: .storage, order: 4),
            "TH0P": Entry(name: "SSD Proximity", category: .storage, order: 5),
            "TH0x": Entry(name: "SSD (NAND)", category: .storage, order: 6),
            "TA0P": Entry(name: "Ambient", category: .system, order: 1),
            "TA1P": Entry(name: "Ambient 2", category: .system, order: 2),
            "TW0P": Entry(name: "Wi-Fi Module", category: .system, order: 3),
            "TPCD": Entry(name: "Platform Controller Hub", category: .system, order: 4),
            "TP0P": Entry(name: "Platform Controller Hub", category: .system, order: 4),
            "Ts0P": Entry(name: "Palm Rest", category: .system, order: 5),
            "Ts1P": Entry(name: "Palm Rest 2", category: .system, order: 6),
            "Ts0S": Entry(name: "Bottom Case", category: .system, order: 7),
            "Ts1S": Entry(name: "Bottom Case 2", category: .system, order: 8),
            "Th2H": Entry(name: "Heatpipe 2", category: .system, order: 13),
            "Ta0P": Entry(name: "Airflow", category: .system, order: 2),
            "TL0P": Entry(name: "Display", category: .system, order: 8),
            "TI0P": Entry(name: "Thunderbolt", category: .system, order: 9),
            "TI1P": Entry(name: "Thunderbolt 2", category: .system, order: 10),
            "Te0T": Entry(name: "Thunderbolt Port", category: .system, order: 11),
            "Th1H": Entry(name: "Heatpipe", category: .system, order: 12),
            "TN0D": Entry(name: "Northbridge Die", category: .system, order: 13),
            "TN0P": Entry(name: "Northbridge Proximity", category: .system, order: 14),
        ]
        return table
    }()

    /// Per-core temperature keys on Intel Macs: TC1C...TC9C → "Core #0"...
    public static func coreIndex(forKey key: String) -> Int? {
        let chars = Array(key)
        guard chars.count == 4, chars[0] == "T", chars[1] == "C", chars[3] == "C",
              let digit = Int(String(chars[2])), digit >= 1 else { return nil }
        return digit - 1
    }

    /// Power keys (W).
    public static let power: [String: Entry] = [
        "PSTR": Entry(name: "System Total", category: .system, order: 1),
        "PDTR": Entry(name: "Power Adapter Input", category: .system, order: 2),
        "PPBR": Entry(name: "Battery Rail", category: .battery, order: 3),
        "PCPC": Entry(name: "CPU Package", category: .cpu, order: 1),
        "PCPT": Entry(name: "CPU Package (Total)", category: .cpu, order: 2),
        "PCPG": Entry(name: "CPU Graphics", category: .cpu, order: 3),
        "PC0C": Entry(name: "CPU Input Rail", category: .cpu, order: 4),
        "PG0R": Entry(name: "GPU Rail", category: .gpu, order: 1),
        "PGTR": Entry(name: "GPU Total", category: .gpu, order: 2),
        "PM0R": Entry(name: "Memory Rail", category: .memory, order: 1),
    ]

    /// Voltage keys (V).
    public static let voltage: [String: Entry] = [
        "VC0C": Entry(name: "CPU Input Rail", category: .cpu, order: 1),
        "VG0C": Entry(name: "GPU Core", category: .gpu, order: 1),
        "VD0R": Entry(name: "Power Adapter Input", category: .system, order: 1),
        "VP0R": Entry(name: "Main 12V Rail", category: .system, order: 2),
        "VM0R": Entry(name: "Memory", category: .memory, order: 1),
    ]

    /// Current keys (A).
    public static let current: [String: Entry] = [
        "IC0C": Entry(name: "CPU Input Rail", category: .cpu, order: 1),
        "IG0C": Entry(name: "GPU Core", category: .gpu, order: 1),
        "ID0R": Entry(name: "Power Adapter Input", category: .system, order: 1),
        "IPBR": Entry(name: "Battery Rail", category: .battery, order: 2),
    ]

    /// Keys that only mirror another key (lower-case SSD aliases, the battery
    /// maximum) and would show the same value twice.
    public static let hiddenTemperatures: Set<String> = ["TH0a", "TH0b", "TBXT", "TaSP"]

    /// Temperatures outside this range are treated as "sensor absent".
    public static let plausibleTemperature: ClosedRange<Double> = 1...130
}
