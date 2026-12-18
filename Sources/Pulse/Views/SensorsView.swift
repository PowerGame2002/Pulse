import AppKit
import PulseCore
import SwiftUI

struct SensorsView: View {
    @Environment(AppModel.self) private var model
    @Binding var search: String
    @Binding var collapsedDevices: Set<String>
    @State private var expandedRows: Set<String> = []
    @State private var selection: String?
    @State private var showHidden = false

    private enum Column {
        static let value: CGFloat = 96
        static let stat: CGFloat = 78
        static let history: CGFloat = 130
    }

    var body: some View {
        let store = model.store
        let settings = model.settings
        let tree = SensorTree(store: store, settings: settings, search: search, showHidden: showHidden)
        VStack(spacing: 0) {
            KindChips()
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            Divider()
            columnHeader
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                    if !tree.favorites.isEmpty {
                        Section {
                            ForEach(tree.favorites) { reading in
                                row(reading, depth: 0, hasChildren: false)
                            }
                        } header: {
                            sectionHeader(title: L10n.t(.favorites), symbol: "star.fill", detail: "",
                                          id: "favorites", color: .yellow)
                        }
                    }
                    ForEach(tree.sections) { section in
                        Section {
                            if !collapsedDevices.contains(section.id) {
                                ForEach(section.groups) { group in
                                    groupHeader(group.kind)
                                    ForEach(group.rows) { item in
                                        row(item.reading, depth: 0, hasChildren: !item.children.isEmpty)
                                        if expandedRows.contains(item.id) || (!search.isEmpty && !item.children.isEmpty) {
                                            ForEach(item.children) { child in
                                                row(child, depth: 1, hasChildren: false)
                                            }
                                        }
                                    }
                                }
                            }
                        } header: {
                            sectionHeader(title: section.device.title, symbol: section.device.category.symbol,
                                          detail: SensorTree.headline(for: section.device, store: store,
                                                                      formatter: settings.formatter),
                                          id: section.id, color: Palette.accent(for: section.device.category))
                        }
                    }
                }
                .padding(.bottom, 12)
            }
            if let selection, store.reading(selection) != nil {
                Divider()
                DetailChart(readingID: selection, color: color(for: selection))
                    .padding(16)
                    .frame(height: 250)
                    .overlay(alignment: .topTrailing) {
                        Button { self.selection = nil } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .padding(8)
                    }
            }
        }
        .toolbar {
            ToolbarItem {
                Toggle(isOn: $showHidden) { Label(L10n.t(.showHidden), systemImage: "eye") }
                    .help(L10n.t(.showHidden))
            }
        }
    }

    private func color(for readingID: String) -> Color {
        guard let reading = model.store.reading(readingID),
              let device = model.store.device(reading.deviceID) else { return .accentColor }
        return Palette.accent(for: device.category)
    }

    // MARK: Header rows

    private var columnHeader: some View {
        HStack(spacing: 0) {
            Text(L10n.t(.columnSensor)).frame(maxWidth: .infinity, alignment: .leading)
            Text(L10n.t(.columnValue)).frame(width: Column.value, alignment: .trailing)
            Text(L10n.t(.columnMin)).frame(width: Column.stat, alignment: .trailing)
            Text(L10n.t(.columnMax)).frame(width: Column.stat, alignment: .trailing)
            Text(L10n.t(.columnAverage)).frame(width: Column.stat, alignment: .trailing)
            Text(L10n.t(.columnHistory)).frame(width: Column.history, alignment: .center)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }

    private func sectionHeader(title: String, symbol: String, detail: String, id: String, color: Color) -> some View {
        let collapsed = collapsedDevices.contains(id)
        return Button {
            withAnimation(.snappy(duration: 0.2)) {
                if collapsed { collapsedDevices.remove(id) } else { collapsedDevices.insert(id) }
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .rotationEffect(.degrees(collapsed ? 0 : 90))
                    .foregroundStyle(.secondary)
                    .frame(width: 12)
                Image(systemName: symbol).foregroundStyle(color).frame(width: 18)
                Text(title).font(.callout.weight(.semibold))
                Spacer()
                Text(detail).font(.caption).monospacedDigit().foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(.bar)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func groupHeader(_ kind: SensorKind) -> some View {
        Label(kind.label, systemImage: kind.symbol)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.leading, 38)
            .padding(.top, 8)
            .padding(.bottom, 2)
    }

    // MARK: Sensor rows

    private func row(_ reading: Reading, depth: Int, hasChildren: Bool) -> some View {
        let settings = model.settings
        let formatter = settings.formatter
        let stats = model.store.stats(for: reading.id)
        let level = settings.thresholds.level(for: reading.value, unit: reading.unit, kind: reading.kind)
        let isSelected = selection == reading.id
        let isFavorite = settings.favorites.contains(reading.id)
        let expanded = expandedRows.contains(reading.id)

        return HStack(spacing: 0) {
            HStack(spacing: 6) {
                if hasChildren {
                    Button {
                        withAnimation(.snappy(duration: 0.2)) {
                            if expanded { expandedRows.remove(reading.id) } else { expandedRows.insert(reading.id) }
                        }
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9, weight: .bold))
                            .rotationEffect(.degrees(expanded ? 90 : 0))
                            .frame(width: 14, height: 14)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                } else {
                    Spacer().frame(width: 14)
                }
                Text(reading.title).lineLimit(1)
                if isFavorite {
                    Image(systemName: "star.fill").font(.system(size: 9)).foregroundStyle(.yellow)
                }
                if settings.menuBarSensors.contains(reading.id) {
                    Image(systemName: "menubar.rectangle").font(.system(size: 9)).foregroundStyle(.secondary)
                }
            }
            .padding(.leading, CGFloat(38 + depth * 18))
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(formatter.string(reading.value, unit: reading.unit))
                .fontWeight(.medium)
                .foregroundStyle(reading.unit == .celsius || reading.kind == .load ? level.color : .primary)
                .frame(width: Column.value, alignment: .trailing)
            statText(stats.min, unit: reading.unit)
            statText(stats.max, unit: reading.unit)
            statText(stats.average, unit: reading.unit)
            Sparkline(points: model.store.history(for: reading.id, last: 190),
                      color: reading.unit == .celsius ? level.color : .accentColor,
                      domain: reading.unit == .percent ? 0...100 : nil, window: 180)
                .frame(width: Column.history - 20, height: settings.compactRows ? 14 : 18)
                .frame(width: Column.history)
        }
        .font(settings.compactRows ? .callout : .body)
        .monospacedDigit()
        .padding(.trailing, 16)
        .padding(.vertical, settings.compactRows ? 2 : 5)
        .background(isSelected ? Color.accentColor.opacity(0.15) : .clear)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { settings.toggleFavorite(reading.id) }
        .onTapGesture { selection = isSelected ? nil : reading.id }
        .contextMenu { contextMenu(for: reading) }
    }

    private func statText(_ value: Double?, unit: SensorUnit) -> some View {
        Text(value.map { model.settings.formatter.string($0, unit: unit) } ?? "–")
            .foregroundStyle(.secondary)
            .frame(width: Column.stat, alignment: .trailing)
    }

    @ViewBuilder
    private func contextMenu(for reading: Reading) -> some View {
        let settings = model.settings
        Button(settings.favorites.contains(reading.id) ? L10n.t(.removeFavorite) : L10n.t(.addFavorite)) {
            settings.toggleFavorite(reading.id)
        }
        if [.temperature, .load, .power, .fan].contains(reading.kind) {
            Button(settings.menuBarSensors.contains(reading.id) ? L10n.t(.hideFromMenuBar) : L10n.t(.showInMenuBar)) {
                settings.toggleMenuBar(reading.id)
            }
        }
        Divider()
        Button(L10n.t(.hideSensor)) {
            if settings.hiddenSensors.contains(reading.id) {
                settings.hiddenSensors.remove(reading.id)
            } else {
                settings.hiddenSensors.insert(reading.id)
            }
        }
        Button(L10n.t(.copyAsText)) {
            let text = "\(reading.title): \(settings.formatter.string(reading.value, unit: reading.unit))"
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        }
    }
}

/// Toggle buttons for the sensor types. Click: show/hide the type.
/// Option-click: show only this type.
struct KindChips: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let settings = model.settings
        let present = Set(model.store.readings.values.map(\.kind))
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(SensorKind.allCases.filter(present.contains), id: \.self) { kind in
                    let active = !settings.hiddenKinds.contains(kind.rawValue)
                    Button {
                        if NSEvent.modifierFlags.contains(.option) || NSEvent.modifierFlags.contains(.shift) {
                            settings.hiddenKinds = Set(SensorKind.allCases.map(\.rawValue)).subtracting([kind.rawValue])
                        } else if active {
                            settings.hiddenKinds.insert(kind.rawValue)
                        } else {
                            settings.hiddenKinds.remove(kind.rawValue)
                        }
                    } label: {
                        Label(kind.label, systemImage: kind.symbol)
                            .font(.caption.weight(.medium))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(active ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.05),
                                        in: Capsule())
                            .overlay(Capsule().strokeBorder(active ? Color.accentColor.opacity(0.6) : .clear))
                            .foregroundStyle(active ? .primary : .secondary)
                    }
                    .buttonStyle(.plain)
                    .help("⌥-click: only this type")
                }
            }
        }
    }
}
