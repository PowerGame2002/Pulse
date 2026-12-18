import Foundation
import PulseCore

/// Display names for what the sensor layer reports. PulseCore names every
/// device and reading in English (stable, also used in CSV headers); the UI
/// shows them in the chosen language through these helpers.
enum SensorNames {
    /// Whole-name translations (English → Hungarian).
    private static let hungarian: [String: String] = [
        // Devices
        "Memory": "Memória", "Battery": "Akkumulátor", "Fans": "Ventilátorok", "System": "Rendszer",
        "Internal Storage": "Belső tároló",
        // CPU / GPU load
        "CPU Total": "CPU összesen", "GPU Total": "GPU összesen", "User": "Felhasználói", "System Total": "Rendszer összesen",
        "Cores (Max)": "Magok (max.)", "Threads (Max)": "Szálak (max.)", "Renderer": "Renderelő", "Tiler": "Csempéző",
        "Memory Allocated": "Lefoglalt memória",
        // Temperatures
        "CPU Die": "CPU lapka", "CPU Die (filtered)": "CPU lapka (szűrt)", "CPU Die (filtered 2)": "CPU lapka (szűrt 2)",
        "CPU Proximity": "CPU környezete", "CPU Heatsink": "CPU hűtőborda", "CPU PECI": "CPU PECI",
        "CPU System Agent": "CPU rendszerügynök", "CPU Graphics": "CPU grafika", "CPU Graphics (iGPU)": "CPU grafika (iGPU)",
        "CPU Package": "CPU tokozás", "CPU Package (Total)": "CPU tokozás (összesen)", "CPU Input Rail": "CPU tápág",
        "GPU Die": "GPU lapka", "GPU Die 2": "GPU lapka 2", "GPU Die 2 (filtered)": "GPU lapka 2 (szűrt)",
        "GPU Die (discrete)": "GPU lapka (dedikált)", "GPU Diode": "GPU dióda", "GPU Proximity": "GPU környezete",
        "GPU Heatsink": "GPU hűtőborda", "GPU Core": "GPU mag", "GPU Rail": "GPU tápág", "GPU Fan": "GPU ventilátor",
        "Memory Proximity": "Memória környezete", "Memory Slot": "Memóriafoglalat", "Memory Rail": "Memória tápág",
        "Northbridge Die": "Északi híd lapka", "Northbridge Proximity": "Északi híd környezete",
        "Platform Controller Hub": "Platformvezérlő (PCH)", "Palm Rest": "Csuklótámasz", "Palm Rest 2": "Csuklótámasz 2",
        "Bottom Case": "Alsó burkolat", "Bottom Case 2": "Alsó burkolat 2", "Ambient": "Környezet", "Ambient 2": "Környezet 2",
        "Airflow": "Légáram", "Heatpipe": "Hőcső", "Heatpipe 2": "Hőcső 2", "Display": "Kijelző",
        "Wi-Fi Module": "Wi-Fi modul", "Thunderbolt": "Thunderbolt", "Thunderbolt 2": "Thunderbolt 2",
        "Thunderbolt Port": "Thunderbolt port", "Battery Cell 1": "Akkucella 1", "Battery Cell 2": "Akkucella 2",
        "Battery (gauge)": "Akku (mérőchip)", "Battery Rail": "Akku tápág", "SSD Proximity": "SSD környezete",
        "SSD (NAND)": "SSD (NAND)", "Image Signal Processor": "Képjelprocesszor", "Neural Engine": "Neural Engine",
        "Main 12V Rail": "Fő 12 V-os tápág", "Power Adapter Input": "Töltő bemenet",
        // Memory
        "Memory Used": "Használt memória", "App Memory": "Alkalmazásmemória", "Wired": "Rögzített",
        "Compressed": "Tömörített", "Cached Files": "Gyorsítótárazott fájlok", "Swap Used": "Használt swap",
        "Free": "Szabad", "Available": "Elérhető", "Used": "Használt",
        // Storage / network
        "Read Speed": "Olvasási sebesség", "Write Speed": "Írási sebesség", "Data Read": "Olvasott adat",
        "Data Written": "Írt adat", "Space Used": "Foglalt hely", "Capacity": "Kapacitás",
        "Download Speed": "Letöltési sebesség", "Upload Speed": "Feltöltési sebesség",
        "Downloaded (session)": "Letöltve (munkamenet)", "Uploaded (session)": "Feltöltve (munkamenet)",
        // Battery
        "Charge Level": "Töltöttség", "Health": "Egészség", "Cycle Count": "Ciklusszám",
        "Design Capacity": "Gyári kapacitás", "Full Charge Capacity": "Teljes töltési kapacitás",
        "Remaining Capacity": "Maradék kapacitás", "Wear Level": "Kopás",
        "Time to Full": "Teljes töltésig", "Time Remaining": "Hátralévő idő",
        "Charge Rate": "Töltési teljesítmény", "Discharge Rate": "Merülési teljesítmény", "Normal": "Normál",
        // Fans
        "Minimum": "Minimum", "Maximum": "Maximum",
        // Device details
        "Integrated": "Integrált", "Discrete": "Dedikált", "Internal": "Belső", "External": "Külső",
        "System volume": "Rendszerkötet", "Charging": "Töltődik", "On power adapter": "Hálózatról",
        "On battery": "Akkuról", "Check Battery": "Akku ellenőrzése javasolt",
        "Service Recommended": "Szerviz javasolt", "Permanent Failure": "Végleges hiba", "Good": "Jó",
    ]

    /// Numbered names: "Core #3" → "Mag #3".
    private static let patterns: [(prefix: String, hungarian: String)] = [
        ("E-Core #", "E-mag #"), ("P-Core #", "P-mag #"), ("Core #", "Mag #"),
        ("Thread #", "Szál #"), ("Fan #", "Ventilátor #"),
    ]

    @MainActor static func translate(_ english: String) -> String {
        guard L10n.language.resolved == .hungarian else { return english }
        if let exact = hungarian[english] { return exact }
        for pattern in patterns where english.hasPrefix(pattern.prefix) {
            return pattern.hungarian + english.dropFirst(pattern.prefix.count)
        }
        // "4 cores", "8 threads"
        if let match = english.wholeMatch(of: /(\d+) (cores|threads)/) {
            return "\(match.1) \(match.2 == "cores" ? "mag" : "szál")"
        }
        return english
    }

    /// Details are " · "-joined parts; each part is translated on its own.
    @MainActor static func translateDetail(_ english: String) -> String {
        english.components(separatedBy: " · ").map(translate).joined(separator: " · ")
    }
}

extension Reading {
    /// The name shown to the user.
    @MainActor var title: String {
        kind == .fan && parentID == nil ? L10n.fanName(name) : SensorNames.translate(name)
    }
}

extension Device {
    @MainActor var title: String { SensorNames.translate(name) }
    @MainActor var subtitle: String? { detail.map(SensorNames.translateDetail) }
}
