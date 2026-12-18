import AppKit
import PulseCore
import SwiftUI

/// The full sensor list rendered as a card, for the PNG snapshot. Unlike the
/// on-screen list it is not scrollable: every visible row is included.
struct SnapshotView: View {
    let tree: SensorTree
    let store: SensorStore
    let settings: AppSettings
    let date: Date

    var body: some View {
        let formatter = settings.formatter
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 34, height: 34)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Pulse").font(.title3.weight(.bold))
                    Text(date, format: .dateTime.year().month().day().hour().minute().second())
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text(SystemInfo.cpuName).font(.caption).foregroundStyle(.secondary)
            }
            ForEach(tree.sections) { section in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Image(systemName: section.device.category.symbol)
                            .foregroundStyle(Palette.accent(for: section.device.category))
                        Text(section.device.title).font(.headline)
                        Spacer()
                        Text(SensorTree.headline(for: section.device, store: store, formatter: formatter))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    ForEach(section.groups) { group in
                        ForEach(group.rows) { row in
                            snapshotRow(row.reading, indent: 0)
                            ForEach(row.children) { child in snapshotRow(child, indent: 1) }
                        }
                    }
                }
                .padding(12)
                .background(Color(white: 0.16), in: RoundedRectangle(cornerRadius: 10))
            }
        }
        .padding(20)
        .frame(width: 620)
        .background(Color(white: 0.1))
        .environment(\.colorScheme, .dark)
        .foregroundStyle(.white)
    }

    private func snapshotRow(_ reading: Reading, indent: Int) -> some View {
        let level = settings.thresholds.level(for: reading.value, unit: reading.unit, kind: reading.kind)
        let colored = reading.unit == .celsius || reading.kind == .load
        return HStack {
            Text(reading.title).padding(.leading, CGFloat(indent * 16)).foregroundStyle(.white.opacity(0.85))
            Spacer()
            Sparkline(points: store.history(for: reading.id, last: 180),
                      color: colored ? level.color : .blue, domain: reading.unit == .percent ? 0...100 : nil,
                      window: 180, animated: false)
                .frame(width: 90, height: 14)
            Text(settings.formatter.string(reading.value, unit: reading.unit))
                .monospacedDigit()
                .fontWeight(.medium)
                .foregroundStyle(colored ? level.color : .white)
                .frame(width: 100, alignment: .trailing)
        }
        .font(.callout)
    }
}

enum SnapshotExporter {
    /// Renders the snapshot, saves it to ~/Pictures/Pulse and copies it.
    @MainActor
    static func export(model: AppModel, search: String) -> URL? {
        let date = Date()
        let tree = SensorTree(store: model.store, settings: model.settings, search: search)
        let renderer = ImageRenderer(content: SnapshotView(tree: tree, store: model.store,
                                                           settings: model.settings, date: date))
        renderer.scale = 2
        guard let image = renderer.nsImage,
              let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff),
              let png = bitmap.representation(using: .png, properties: [:]) else { return nil }

        let pictures = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Pictures")
        let directory = pictures.appendingPathComponent("Pulse", isDirectory: true)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let url = directory.appendingPathComponent("Pulse \(formatter.string(from: date)).png")
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try png.write(to: url, options: .atomic)
        } catch {
            return nil
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([image])
        return url
    }
}
