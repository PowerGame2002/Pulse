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
            UpdateBox().padding(.top, 8)
        }
        .frame(maxWidth: .infinity)
        .padding(30)
    }
}

private struct UpdateBox: View {
    @State private var updater = Updater.shared

    var body: some View {
        @Bindable var updater = updater
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Button(L10n.pick("Frissítés keresése", "Check for updates")) {
                    Task { await updater.check(userInitiated: true) }
                }
                .disabled(busy)
                if busy { ProgressView().controlSize(.small) }
            }
            Text(status).font(.caption).foregroundStyle(.secondary)
            Toggle(L10n.pick("Naponta egyszer magától is nézze", "Check automatically once a day"),
                   isOn: $updater.automaticChecks)
                .toggleStyle(.checkbox)
                .font(.caption)
        }
    }

    private var busy: Bool {
        switch updater.state {
        case .checking, .downloading, .installing: return true
        default: return false
        }
    }

    private var status: String {
        switch updater.state {
        case .idle: return " "
        case .checking: return L10n.pick("Keresés…", "Checking…")
        case .upToDate: return L10n.pick("Ez a legfrissebb verzió.", "You have the latest version.")
        case .available(let v): return L10n.pick("Elérhető: \(v)", "Available: \(v)")
        case .downloading: return L10n.pick("Letöltés…", "Downloading…")
        case .installing: return L10n.pick("Telepítés, a Pulse mindjárt újraindul…", "Installing, Pulse restarts in a moment…")
        case .failed(let why): return L10n.pick("Nem sikerült: ", "Failed: ") + why
        }
    }
}
