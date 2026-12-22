import AppKit
import Foundation
import Observation

/// Self-updater backed by the GitHub Releases of the public repository.
///
/// A release is `vX.Y.Z` with one asset, `Pulse-X.Y.Z.zip` (a zipped
/// `Pulse.app`, made by `tools/release.sh`). The update is downloaded with
/// URLSession, so it carries no quarantine flag; the new bundle is checked
/// (bundle id, version, code signature) before it replaces the running one.
@MainActor
@Observable
final class Updater {
    static let shared = Updater()

    nonisolated static let repository = "PowerGame2002/Pulse"
    static var releasesPage: URL { URL(string: "https://github.com/\(repository)/releases/latest")! }

    enum State: Equatable {
        case idle
        case checking
        case upToDate
        case available(version: String)
        case downloading
        case installing
        case failed(String)
    }

    struct Release: Equatable {
        let version: String
        let notes: String
        let download: URL
    }

    private(set) var state: State = .idle
    private(set) var latest: Release?

    var automaticChecks: Bool {
        didSet { UserDefaults.standard.set(automaticChecks, forKey: Self.autoKey) }
    }

    private static let autoKey = "updater.automaticChecks"
    private static let lastCheckKey = "updater.lastCheck"
    private static let skippedKey = "updater.skippedVersion"

    private init() {
        automaticChecks = UserDefaults.standard.object(forKey: Self.autoKey) as? Bool ?? true
    }

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    /// Numeric comparison of dotted versions ("0.10.0" > "0.9.3").
    nonisolated static func isNewer(_ candidate: String, than current: String) -> Bool {
        func parts(_ v: String) -> [Int] {
            v.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
                .split(separator: ".").map { Int($0.prefix { $0.isNumber }) ?? 0 }
        }
        let a = parts(candidate), b = parts(current)
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0, y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    /// Called at every launch, unless the user turned it off.
    func checkInBackgroundIfDue() {
        guard automaticChecks else { return }
        Task {
            try? await Task.sleep(for: .seconds(8))
            // Quiet: the sidebar footer lights up when there is something new.
            await check(userInitiated: false, quiet: true)
        }
    }

    func check(userInitiated: Bool, quiet: Bool = false) async {
        if case .downloading = state { return }
        if case .installing = state { return }
        state = .checking
        do {
            let release = try await Self.fetchLatest()
            UserDefaults.standard.set(Date(), forKey: Self.lastCheckKey)
            latest = release
            if let release, Self.isNewer(release.version, than: Self.currentVersion) {
                state = .available(version: release.version)
                let skipped = UserDefaults.standard.string(forKey: Self.skippedKey)
                if !quiet && (userInitiated || skipped != release.version) {
                    offer(release)
                }
            } else {
                state = .upToDate
                if userInitiated && !quiet { tellUpToDate() }
            }
        } catch {
            state = userInitiated ? .failed(error.localizedDescription) : .idle
        }
    }

    private func tellUpToDate() {
        let alert = NSAlert()
        alert.messageText = L10n.pick("A legfrissebb verzió fut", "You're up to date")
        alert.informativeText = L10n.pick("Pulse \(Self.currentVersion)", "Pulse \(Self.currentVersion)")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    private func offer(_ release: Release) {
        let alert = NSAlert()
        alert.messageText = L10n.pick("Új Pulse verzió: \(release.version)", "Pulse \(release.version) is available")
        let notes = release.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        alert.informativeText = L10n.pick(
            "Jelenleg a \(Self.currentVersion) fut. A frissítés letöltődik, és a Pulse magától újraindul.",
            "You have \(Self.currentVersion). The update downloads and Pulse restarts by itself."
        ) + (notes.isEmpty ? "" : "\n\n" + String(notes.prefix(600)))
        alert.addButton(withTitle: L10n.pick("Frissítés most", "Update now"))
        alert.addButton(withTitle: L10n.pick("Később", "Later"))
        alert.addButton(withTitle: L10n.pick("Ezt kihagyom", "Skip this version"))
        NSApp.activate(ignoringOtherApps: true)
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            Task { await install(release) }
        case .alertThirdButtonReturn:
            UserDefaults.standard.set(release.version, forKey: Self.skippedKey)
        default:
            break
        }
    }

    func installLatest() {
        guard let latest else { return }
        Task { await install(latest) }
    }

    // MARK: - GitHub

    nonisolated static func fetchLatest() async throws -> Release? {
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(repository)/releases/latest")!)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Pulse-Updater", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 20
        let (data, response) = try await URLSession.shared.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if code == 404 { return nil }
        guard code == 200 else { throw UpdateError.http(code) }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = json["tag_name"] as? String,
              let assets = json["assets"] as? [[String: Any]] else { throw UpdateError.badResponse }
        let version = tag.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
        guard let asset = assets.first(where: { ($0["name"] as? String)?.hasSuffix(".zip") == true }),
              let link = asset["browser_download_url"] as? String,
              let url = URL(string: link) else { throw UpdateError.noAsset }
        return Release(version: version, notes: json["body"] as? String ?? "", download: url)
    }

    // MARK: - Install

    enum UpdateError: LocalizedError {
        case http(Int), badResponse, noAsset, badBundle(String), notWritable

        var errorDescription: String? {
            switch self {
            case .http(let code): return "GitHub HTTP \(code)"
            case .badResponse: return "GitHub: unexpected answer"
            case .noAsset: return "The release has no download"
            case .badBundle(let why): return "The downloaded app failed a check: \(why)"
            case .notWritable: return "No permission to replace the app in its folder"
            }
        }
    }

    private func install(_ release: Release) async {
        state = .downloading
        do {
            let current = Bundle.main.bundleURL
            let parent = current.deletingLastPathComponent()
            guard FileManager.default.isWritableFile(atPath: parent.path) else { throw UpdateError.notWritable }

            let work = FileManager.default.temporaryDirectory
                .appendingPathComponent("pulse-update-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
            let (zip, response) = try await URLSession.shared.download(from: release.download)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard code == 200 else { throw UpdateError.http(code) }

            state = .installing
            let unpacked = work.appendingPathComponent("unpacked", isDirectory: true)
            try await Self.run("/usr/bin/ditto", ["-x", "-k", zip.path, unpacked.path])
            let newApp = unpacked.appendingPathComponent("Pulse.app")
            try await Self.verify(newApp, expectedVersion: release.version)

            // Stage next to the running app (same volume, so the final swap is a rename).
            let staged = parent.appendingPathComponent(".Pulse-update-\(release.version).app")
            try? FileManager.default.removeItem(at: staged)
            try FileManager.default.moveItem(at: newApp, to: staged)
            try? FileManager.default.removeItem(at: work)

            try Self.launchSwapper(staged: staged, target: current)
            NSApp.terminate(nil)
        } catch {
            state = .failed(error.localizedDescription)
            let alert = NSAlert()
            alert.messageText = L10n.pick("A frissítés nem sikerült", "The update failed")
            alert.informativeText = error.localizedDescription + "\n\n" + L10n.pick(
                "Letöltheted kézzel is a GitHubról.", "You can download it by hand from GitHub.")
            alert.addButton(withTitle: L10n.pick("Letöltési oldal", "Open download page"))
            alert.addButton(withTitle: "OK")
            if alert.runModal() == .alertFirstButtonReturn {
                NSWorkspace.shared.open(Self.releasesPage)
            }
        }
    }

    nonisolated private static func verify(_ app: URL, expectedVersion: String) async throws {
        guard let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")) else {
            throw UpdateError.badBundle("no Info.plist")
        }
        guard info["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier else {
            throw UpdateError.badBundle("bundle id")
        }
        guard info["CFBundleShortVersionString"] as? String == expectedVersion else {
            throw UpdateError.badBundle("version")
        }
        try await run("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path])
    }

    /// A detached shell waits for this process to exit, swaps the bundles and
    /// opens the new one. The old bundle is kept until the new one is in place.
    nonisolated private static func launchSwapper(staged: URL, target: URL) throws {
        let pid = ProcessInfo.processInfo.processIdentifier
        let backup = target.deletingLastPathComponent()
            .appendingPathComponent(".Pulse-previous.app").path
        let script = """
        while kill -0 \(pid) 2>/dev/null; do sleep 0.2; done
        rm -rf '\(backup)'
        mv '\(target.path)' '\(backup)' || exit 1
        if mv '\(staged.path)' '\(target.path)'; then
            rm -rf '\(backup)'
        else
            mv '\(backup)' '\(target.path)'
        fi
        xattr -dr com.apple.quarantine '\(target.path)' 2>/dev/null
        open '\(target.path)'
        """
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", script]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
    }

    nonisolated private static func run(_ tool: String, _ arguments: [String]) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: tool)
            process.arguments = arguments
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            process.terminationHandler = { p in
                if p.terminationStatus == 0 {
                    continuation.resume()
                } else {
                    continuation.resume(throwing: UpdateError.badBundle("\((tool as NSString).lastPathComponent) exit \(p.terminationStatus)"))
                }
            }
            do { try process.run() } catch { continuation.resume(throwing: error) }
        }
    }
}
