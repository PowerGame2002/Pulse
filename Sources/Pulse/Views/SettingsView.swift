import PulseCore
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        TabView {
            GeneralSettings()
                .tabItem { Label(L10n.t(.general), systemImage: "gearshape") }
            MenuBarSettings()
                .tabItem { Label(L10n.t(.menuBar), systemImage: "menubar.rectangle") }
            UpdateSettings()
                .tabItem { Label(L10n.pick("Frissítés", "Updates"), systemImage: "arrow.triangle.2.circlepath") }
            AboutSettings()
                .tabItem { Label(L10n.t(.about), systemImage: "info.circle") }
        }
        .frame(width: 520)
        .padding(.vertical, 8)
    }
}

private struct GeneralSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var settings = model.settings
        Form {
            Section(L10n.t(.display)) {
                Picker(L10n.t(.language), selection: $settings.language) {
                    Text(L10n.t(.systemLanguage)).tag(AppLanguage.system)
                    Text("Magyar").tag(AppLanguage.hungarian)
                    Text("English").tag(AppLanguage.english)
                }
                Picker(L10n.t(.temperatureUnit), selection: $settings.temperatureScale) {
                    Text("°C").tag(TemperatureScale.celsius)
                    Text("°F").tag(TemperatureScale.fahrenheit)
                }
                .pickerStyle(.segmented)
                LabeledContent(L10n.t(.warmThreshold)) {
                    Stepper("\(Int(settings.warmThreshold)) °C", value: $settings.warmThreshold,
                            in: 40...(settings.hotThreshold - 5), step: 5)
                }
                LabeledContent(L10n.t(.hotThreshold)) {
                    Stepper("\(Int(settings.hotThreshold)) °C", value: $settings.hotThreshold,
                            in: (settings.warmThreshold + 5)...110, step: 5)
                }
                Toggle(L10n.t(.compactRows), isOn: $settings.compactRows)
                Picker(L10n.t(.updateInterval), selection: $settings.updateInterval) {
                    Text("0.5 s").tag(0.5)
                    Text("1 s").tag(1.0)
                    Text("2 s").tag(2.0)
                    Text("5 s").tag(5.0)
                }
                .onChange(of: settings.updateInterval) { model.applyUpdateInterval() }
            }
            Section(L10n.t(.startup)) {
                Toggle(L10n.t(.launchAtLogin), isOn: Binding(get: { model.launchAtLogin },
                                                            set: { model.launchAtLogin = $0 }))
                Toggle(L10n.t(.keepInMenuBar), isOn: $settings.keepInMenuBar)
            }
            Section(L10n.t(.privacy)) {
                Text(L10n.t(.privacyText)).font(.callout).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

private struct MenuBarSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let settings = model.settings
        let store = model.store
        Form {
            Section(L10n.t(.menuBarSensors)) {
                let sensors = settings.menuBarSensors.compactMap { store.reading($0) }
                if sensors.isEmpty {
                    Text(L10n.t(.menuBarEmpty)).foregroundStyle(.secondary)
                } else {
                    HStack {
                        MenuBarLabelContent(store: store, settings: settings)
                        Spacer()
                    }
                    .padding(6)
                    .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 6))
                    ForEach(sensors) { reading in
                        HStack {
                            Text(store.device(reading.deviceID)?.title ?? "").foregroundStyle(.secondary)
                            Text(reading.title)
                            Spacer()
                            Button(role: .destructive) {
                                settings.toggleMenuBar(reading.id)
                            } label: {
                                Image(systemName: "minus.circle.fill")
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.red)
                        }
                    }
                    Text(L10n.t(.menuBarEmpty)).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct AboutSettings: View {
    var body: some View {
        VStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 96, height: 96)
            Text("Pulse").font(.title.weight(.semibold))
            Text(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev")
                .foregroundStyle(.secondary)
            Text(L10n.t(.aboutText)).foregroundStyle(.secondary)
            Text(SystemInfo.cpuName + " · " + SystemInfo.modelIdentifier)
                .font(.caption).foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity)
        .padding(30)
    }
}

private struct UpdateSettings: View {
    @State private var updater = Updater.shared

    var body: some View {
        @Bindable var updater = updater
        Form {
            Section {
                LabeledContent(L10n.pick("Telepített verzió", "Installed version")) {
                    Text(Updater.currentVersion).monospacedDigit().fontWeight(.semibold)
                }
                LabeledContent(L10n.pick("Legújabb verzió", "Latest version")) {
                    HStack(spacing: 6) {
                        if busy { ProgressView().controlSize(.small) }
                        Text(updater.latest?.version ?? "–").monospacedDigit()
                    }
                }
                HStack(spacing: 8) {
                    Image(systemName: statusSymbol).foregroundStyle(statusColor)
                    Text(status)
                    Spacer()
                    if case .available = updater.state {
                        Button(L10n.pick("Frissítés most", "Update now")) { updater.installLatest() }
                            .buttonStyle(.borderedProminent)
                    }
                    Button(L10n.pick("Frissítés keresése", "Check now")) {
                        Task { await updater.check(userInitiated: true, quiet: true) }
                    }
                    .disabled(busy)
                }
            }
            if let notes = updater.latest?.notes.trimmingCharacters(in: .whitespacesAndNewlines), !notes.isEmpty {
                Section(L10n.pick("Újdonságok a \(updater.latest?.version ?? "")-ban", "What's new in \(updater.latest?.version ?? "")")) {
                    ScrollView {
                        Text(notes).font(.callout).frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                    .frame(maxHeight: 150)
                }
            }
            Section {
                Toggle(L10n.pick("Minden indításkor nézze meg, van-e új verzió",
                                 "Check for a new version every time Pulse starts"),
                       isOn: $updater.automaticChecks)
                Link(L10n.pick("Összes kiadás a GitHubon", "All releases on GitHub"),
                     destination: URL(string: "https://github.com/\(Updater.repository)/releases")!)
                    .font(.callout)
            }
        }
        .formStyle(.grouped)
        .task {
            if updater.state == .idle { await updater.check(userInitiated: true, quiet: true) }
        }
    }

    private var busy: Bool {
        switch updater.state {
        case .checking, .downloading, .installing: return true
        default: return false
        }
    }

    private var statusSymbol: String {
        switch updater.state {
        case .upToDate: "checkmark.circle.fill"
        case .available: "arrow.down.circle.fill"
        case .failed: "exclamationmark.triangle.fill"
        default: "clock"
        }
    }

    private var statusColor: Color {
        switch updater.state {
        case .upToDate: .green
        case .available: .blue
        case .failed: .orange
        default: .secondary
        }
    }

    private var status: String {
        switch updater.state {
        case .idle: return L10n.pick("Még nem kerestem.", "Not checked yet.")
        case .checking: return L10n.pick("Keresés…", "Checking…")
        case .upToDate: return L10n.pick("A legfrissebb verzió fut.", "You have the latest version.")
        case .available(let v): return L10n.pick("Új verzió érhető el: \(v)", "New version available: \(v)")
        case .downloading: return L10n.pick("Letöltés…", "Downloading…")
        case .installing: return L10n.pick("Telepítés, a Pulse mindjárt újraindul…", "Installing, Pulse restarts in a moment…")
        case .failed(let why): return L10n.pick("Nem sikerült: ", "Failed: ") + why
        }
    }
}
