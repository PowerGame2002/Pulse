import PulseCore

/// The filtered, grouped sensor list shared by the sensor view, the snapshot
/// and "copy as text": device → type group → rows (with nested children).
struct SensorTree {
    struct Row: Identifiable {
        let reading: Reading
        let children: [Reading]
        var id: String { reading.id }
    }

    struct Group: Identifiable {
        let kind: SensorKind
        let rows: [Row]
        var id: SensorKind { kind }
    }

    struct Section: Identifiable {
        let device: Device
        let groups: [Group]
        var id: String { device.id }
    }

    let favorites: [Reading]
    let sections: [Section]

    @MainActor
    init(store: SensorStore, settings: AppSettings, search: String, showHidden: Bool = false) {
        let query = search.trimmingCharacters(in: .whitespaces).lowercased()
        let hiddenKinds = settings.hiddenKinds

        func visible(_ reading: Reading) -> Bool {
            if !showHidden && settings.hiddenSensors.contains(reading.id) { return false }
            return !hiddenKinds.contains(reading.kind.rawValue)
        }

        favorites = settings.favorites.compactMap { store.reading($0) }.filter { reading in
            visible(reading) && (query.isEmpty || reading.title.lowercased().contains(query))
        }

        sections = store.devices.compactMap { device in
            let deviceMatches = query.isEmpty || device.title.lowercased().contains(query)
            let readings = store.readings(of: device.id).filter(visible)
            let childrenByParent = Dictionary(grouping: readings.filter { $0.parentID != nil }) { $0.parentID! }
            let parentIDs = Set(readings.map(\.id))
            // A child whose parent is missing is shown at the top level.
            let topLevel = readings.filter { $0.parentID == nil || !parentIDs.contains($0.parentID!) }

            let groups: [Group] = Dictionary(grouping: topLevel, by: \.kind)
                .sorted { $0.key < $1.key }
                .compactMap { kind, readings in
                    let rows = readings.compactMap { reading -> Row? in
                        let children = childrenByParent[reading.id] ?? []
                        let kindMatches = kind.rawValue.contains(query)
                        if deviceMatches || kindMatches || reading.title.lowercased().contains(query) {
                            return Row(reading: reading, children: children)
                        }
                        let matchingChildren = children.filter { $0.title.lowercased().contains(query) }
                        return matchingChildren.isEmpty ? nil : Row(reading: reading, children: matchingChildren)
                    }
                    return rows.isEmpty ? nil : Group(kind: kind, rows: rows)
                }
            return groups.isEmpty ? nil : Section(device: device, groups: groups)
        }
    }

    /// One-line device summary for headers: "72 °C · 12 % · 18.5 W".
    @MainActor
    static func headline(for device: Device, store: SensorStore, formatter: ValueFormatter) -> String {
        let readings = store.readings(of: device.id).filter { $0.parentID == nil }
        var parts: [String] = []
        let summaryTemperature = ["cores", "pcores", "gpusensors"].lazy
            .compactMap { store.reading("\(device.id)/\($0)") }.first
        if let temperature = summaryTemperature
            ?? readings.filter({ $0.kind == .temperature }).max(by: { $0.value < $1.value }) {
            parts.append(formatter.string(temperature.value, unit: .celsius))
        }
        if let load = readings.first(where: { $0.kind == .load }) {
            parts.append(formatter.string(load.value, unit: load.unit))
        }
        if let power = readings.first(where: { $0.kind == .power }) {
            parts.append(formatter.string(power.value, unit: power.unit))
        }
        if let fan = readings.first(where: { $0.kind == .fan }) {
            parts.append(formatter.string(fan.value, unit: fan.unit))
        }
        return parts.joined(separator: " · ")
    }

    /// Plain-text rendering for the clipboard.
    @MainActor
    func text(store: SensorStore, formatter: ValueFormatter) -> String {
        var lines: [String] = []
        for section in sections {
            lines.append(section.device.title)
            for group in section.groups {
                lines.append("  \(group.kind.label)")
                for row in group.rows {
                    lines.append("    \(row.reading.title): \(formatter.string(row.reading.value, unit: row.reading.unit))")
                    for child in row.children {
                        lines.append("      \(child.title): \(formatter.string(child.value, unit: child.unit))")
                    }
                }
            }
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }
}
