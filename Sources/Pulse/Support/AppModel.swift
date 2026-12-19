import AppKit
import Foundation
import Observation
import PulseCore
import ServiceManagement

/// Owns the sampler, the store and everything that reacts to new samples
/// (CSV log, black box). Lives for the whole app run.
@MainActor
@Observable
final class AppModel {
    let store = SensorStore()
    let settings = AppSettings()

    private(set) var isLogging = false
    private(set) var logURL: URL?
    var toast: Toast?
    @ObservationIgnored var didOpenWindowAtLaunch = false

    @ObservationIgnored private var sampler: Sampler?
    @ObservationIgnored private var logger: CSVLogger?
    @ObservationIgnored private let blackBox: BlackBoxRecorder

    struct Toast: Identifiable, Equatable {
        let id = UUID()
        let message: String
        let isError: Bool
    }

    static var supportDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("Pulse", isDirectory: true)
    }

    init() {
        blackBox = BlackBoxRecorder(directory: Self.supportDirectory)
    }

    func start() {
        guard sampler == nil else { return }
        blackBox.beginSession()
        let sampler = Sampler(interval: settings.updateInterval) { [weak self] sample, full in
            Task { @MainActor in
                self?.store.applyLive(sample)
                if full { self?.receive(sample) }
            }
        }
        self.sampler = sampler
        sampler.start()
    }

    func shutdown() {
        sampler?.stop()
        stopLogging()
        blackBox.endSession()
    }

    func applyUpdateInterval() {
        sampler?.setInterval(settings.updateInterval)
    }

    private func receive(_ sample: Sample) {
        store.apply(sample)
        blackBox.record(sample)
        if let logger {
            do {
                try logger.write(sample, devices: Dictionary(uniqueKeysWithValues: store.devices.map { ($0.id, $0) }))
            } catch {
                stopLogging()
                show(L10n.t(.loggingFailed), isError: true)
            }
        }
    }

    // MARK: CSV logging

    func toggleLogging() {
        isLogging ? stopLogging() : startLogging()
    }

    private func startLogging() {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
        do {
            let logger = try CSVLogger(directory: documents.appendingPathComponent("Pulse/Logs", isDirectory: true))
            self.logger = logger
            logURL = logger.url
            isLogging = true
            show("\(L10n.t(.loggingTo)) \(logger.url.lastPathComponent)")
        } catch {
            show(L10n.t(.loggingFailed), isError: true)
        }
    }

    private func stopLogging() {
        logger = nil
        isLogging = false
    }

    // MARK: Crash watch

    var blackBoxes: [(end: Date, url: URL)] { blackBox.preservedBlackBoxes() }

    // MARK: Launch at login

    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do {
                if newValue {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
            } catch {
                show(L10n.t(.launchAtLoginNeedsApp), isError: true)
            }
        }
    }

    // MARK: Feedback

    func show(_ message: String, isError: Bool = false) {
        let toast = Toast(message: message, isError: isError)
        self.toast = toast
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(3))
            if self.toast == toast { self.toast = nil }
        }
    }
}
