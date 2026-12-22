import AppKit
import PulseCore
import SwiftUI

@main
struct PulseApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    init() {
        // `Pulse --dump` prints every sensor once and exits (handy over SSH).
        if CommandLine.arguments.contains("--dump") {
            DumpCommand.run()
            exit(0)
        }
        SingleInstance.handOffIfAlreadyRunning()
    }

    var body: some Scene {
        Window("Pulse", id: "main") {
            ContentView()
                .environment(delegate.model)
                .environment(\.sampleInterval, delegate.model.settings.updateInterval)
        }
        .defaultSize(width: 1120, height: 760)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(after: .appInfo) {
                Button(L10n.pick("Frissítés keresése…", "Check for Updates…")) {
                    Task { await Updater.shared.check(userInitiated: true) }
                }
            }
        }

        Settings {
            SettingsView()
                .environment(delegate.model)
        }

        MenuBarExtra {
            MenuBarPanel()
                .environment(delegate.model)
                .environment(\.sampleInterval, delegate.model.settings.updateInterval)
        } label: {
            MenuBarLabel()
                .environment(delegate.model)
        }
        .menuBarExtraStyle(.window)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()

    private var termSource: DispatchSourceSignal?

    func applicationDidFinishLaunching(_ notification: Notification) {
        model.start()
        // `kill` / logout send SIGTERM: quit through AppKit so the session
        // ends cleanly instead of looking like a crash.
        signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        source.setEventHandler { [weak self] in
            // An open sheet makes AppKit postpone terminate(); a signal must
            // still end the app, so close the session and exit directly.
            for window in NSApp.windows { window.attachedSheet.map { window.endSheet($0) } }
            NSApp.terminate(nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                self?.model.shutdown()
                exit(0)
            }
        }
        source.resume()
        termSource = source
        WindowCapture.scheduleIfRequested()
        Updater.shared.checkInBackgroundIfDue()
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.shutdown()
    }

    /// With "keep running in the menu bar", closing the window hides the Dock
    /// icon instead of quitting.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        if model.settings.keepInMenuBar {
            NSApp.setActivationPolicy(.accessory)
            return false
        }
        return true
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        NSApp.setActivationPolicy(.regular)
        return true
    }
}

/// Prints every sensor of one sampling pass, grouped by device.
enum DumpCommand {
    static func run() {
        let sample = Sampler.sampleOnce()
        let formatter = ValueFormatter()
        for device in sample.devices.sorted(by: { $0.category < $1.category }) {
            print("\(device.name)  [\(device.id)]\(device.detail.map { "  \($0)" } ?? "")")
            let readings = sample.readings.filter { $0.deviceID == device.id }
                .sorted { ($0.kind, $0.order, $0.name) < ($1.kind, $1.order, $1.name) }
            for reading in readings {
                let indent = reading.parentID == nil ? "  " : "      "
                let name = (indent + reading.name).padding(toLength: 40, withPad: " ", startingAt: 0)
                print("\(name)\(formatter.string(reading.value, unit: reading.unit))")
            }
            print("")
        }
    }
}

/// Developer aid: `Pulse --capture <file.png> [seconds]` saves an image of the
/// main window after a delay, without needing the Screen Recording permission
/// (the app draws its own window).
@MainActor
enum WindowCapture {
    static func scheduleIfRequested() {
        let arguments = CommandLine.arguments
        guard let index = arguments.firstIndex(of: "--capture"), index + 1 < arguments.count else { return }
        let path = arguments[index + 1]
        let delay = index + 2 < arguments.count ? Double(arguments[index + 2]) ?? 8 : 8
        // Optional `--window-height <points>` shows more of the page.
        let height = arguments.firstIndex(of: "--window-height").flatMap { index in
            index + 1 < arguments.count ? Double(arguments[index + 1]) : nil
        }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            if let height, let window = NSApp.windows.first(where: { $0.isVisible && $0.frame.width > 400 }) {
                var frame = window.frame
                frame.origin.y += frame.height - height
                frame.size.height = height
                window.setFrame(frame, display: true)
            }
            try? await Task.sleep(for: .seconds(max(0, delay - 2)))
            capture(to: URL(fileURLWithPath: path))
        }
    }

    static func capture(to url: URL) {
        let windows = NSApp.windows.filter { $0.isVisible && $0.level == .normal && $0.frame.width > 400 }
        // An open sheet is what the user looks at: capture it instead.
        // `--capture-key` captures whichever window is in front (e.g. Settings).
        let main = CommandLine.arguments.contains("--capture-key") ? (NSApp.keyWindow ?? windows.first) : windows.first
        guard let window = main?.attachedSheet ?? main,
              let view = window.contentView?.superview ?? window.contentView,
              let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            FileHandle.standardError.write(Data("capture: no window (\(NSApp.windows.count) total)\n".utf8))
            return
        }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try? bitmap.representation(using: .png, properties: [:])?.write(to: url)
    }
}


/// Opening Pulse again while it runs brings the running copy forward instead
/// of starting a second one (two copies would sample and drive the fans twice).
enum SingleInstance {
    static func handOffIfAlreadyRunning() {
        // Developer aids (`--capture`, `--page`, ...) may run next to the installed app.
        guard !CommandLine.arguments.dropFirst().contains(where: { $0.hasPrefix("--") }),
              let bundleID = Bundle.main.bundleIdentifier else { return }
        let me = ProcessInfo.processInfo.processIdentifier
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .filter { $0.processIdentifier != me && !$0.isTerminated }
        guard let running = others.first else { return }
        running.activate()
        // Ask the running copy to show its window (it may live only in the menu bar).
        DistributedNotificationCenter.default().postNotificationName(
            showWindowNotification, object: nil, userInfo: nil, deliverImmediately: true)
        exit(0)
    }

    static let showWindowNotification = Notification.Name("app.pulse.showMainWindow")
}
