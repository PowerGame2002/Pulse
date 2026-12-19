import AppKit
import PulseCore
import SwiftUI

/// The app's side of fan control: edits the config the root helper reads,
/// installs the helper, and shows what it is doing.
@MainActor
@Observable
final class FanControlModel {
    var config: FanControlConfig
    private(set) var status: FanControlStatus?
    private(set) var installed = FanControlFiles.helperInstalled
    private(set) var helperOutdated = false
    private(set) var busy = false
    var error: String?
    private var saveTask: Task<Void, Never>?
    private var savePending = false

    /// Cheap on purpose: SwiftUI may build this every time the parent
    /// view is rebuilt. The file reads happen in `load()`, from `.task`.
    init() {
        config = FanControlConfig()
    }

    func load() {
        config = FanControlFiles.loadConfig() ?? FanControlConfig()
        refresh()
        checkHelperVersion()
    }

    /// The helper copy inside this app bundle.
    static var bundledHelper: URL? {
        let url = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/PulseFanHelper")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// Cheap: runs every second while the fan sheet is open.
    func refresh() {
        // Dev aid: preview the controls without installing the helper.
        installed = FanControlFiles.helperInstalled || CommandLine.arguments.contains("--preview-fan-control")
        status = FanControlFiles.loadStatus()
        // Pick up changes made elsewhere (the menu bar panel and the fan
        // sheet each hold a model), unless our own save is still pending.
        if !savePending, let saved = FanControlFiles.loadConfig(), saved != config {
            config = saved
        }
    }

    /// Compares the installed helper with the bundled one (reads both files).
    func checkHelperVersion() {
        guard installed, let bundled = Self.bundledHelper else {
            helperOutdated = false
            return
        }
        helperOutdated = !FileManager.default.contentsEqual(atPath: bundled.path, andPath: FanControlFiles.helperPath)
    }

    /// True when the helper has reported within the last few seconds.
    var helperRunning: Bool {
        guard let status else { return false }
        return Date().timeIntervalSince(status.time) < 5
    }

    func fan(_ index: Int) -> FanControlConfig.Fan { config.fan(index) }

    func setFan(_ index: Int, _ fan: FanControlConfig.Fan) {
        while config.fans.count <= index { config.fans.append(.init()) }
        config.fans[index] = fan
        // Touching a single fan means the user wants their own settings.
        config.profile = .custom
        config.autoSwitch = false
        scheduleSave()
    }

    func setProfile(_ profile: FanControlConfig.Profile) {
        config.profile = profile
        config.autoSwitch = false
        scheduleSave()
    }

    /// The profile in force now, by the helper's last power reading.
    var activeProfile: FanControlConfig.Profile {
        config.activeProfile(onAC: status?.onAC ?? true)
    }

    func scheduleSave() {
        saveTask?.cancel()
        savePending = true
        saveTask = Task { [config] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            do {
                try FanControlFiles.save(config)
            } catch {
                self.error = error.localizedDescription
            }
            self.savePending = false
        }
    }

    /// Every fan back to the Mac.
    func releaseAll() {
        for index in config.fans.indices { config.fans[index].mode = .system }
        config.profile = .system
        config.autoSwitch = false
        scheduleSave()
    }

    func install() {
        guard let helper = Self.bundledHelper else {
            error = L10n.pick("A vezérlő nincs benne az alkalmazásban.", "The helper is missing from the app.")
            return
        }
        run(script: Self.installScript(helper: helper.path, user: NSUserName()))
    }

    func uninstall() {
        run(script: Self.uninstallScript)
    }

    private func run(script: String) {
        busy = true
        error = nil
        Task.detached {
            let result = Self.runAsAdministrator(script)
            await MainActor.run {
                self.busy = false
                if let result { self.error = result }
                self.refresh()
                self.checkHelperVersion()
            }
        }
    }

    /// Asks for the administrator password (the system dialog) and runs the
    /// script as root. Returns an error message, nil on success.
    nonisolated static func runAsAdministrator(_ script: String) -> String? {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("pulse-fan-\(UUID().uuidString).sh")
        do {
            try script.write(to: file, atomically: true, encoding: .utf8)
        } catch {
            return error.localizedDescription
        }
        defer { try? FileManager.default.removeItem(at: file) }
        let source = "do shell script \"/bin/sh \" & quoted form of \"\(file.path)\" with administrator privileges"
        var info: NSDictionary?
        guard let apple = NSAppleScript(source: source) else { return "AppleScript" }
        apple.executeAndReturnError(&info)
        if let info {
            // -128: the user pressed Cancel.
            if (info[NSAppleScript.errorNumber] as? Int) == -128 { return nil }
            return info[NSAppleScript.errorMessage] as? String ?? "\(info)"
        }
        return nil
    }

    nonisolated static func installScript(helper: String, user: String) -> String {
        let plist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>Label</key><string>\(FanControlFiles.helperLabel)</string>
            <key>ProgramArguments</key><array><string>\(FanControlFiles.helperPath)</string></array>
            <key>RunAtLoad</key><true/>
            <key>KeepAlive</key><true/>
            <key>StandardOutPath</key><string>/var/log/pulse-fanhelper.log</string>
            <key>StandardErrorPath</key><string>/var/log/pulse-fanhelper.log</string>
        </dict>
        </plist>
        """
        let folder = FanControlFiles.folder.path
        let config = FanControlFiles.configFolder.path
        // `do shell script` runs with a bare PATH (/usr/bin:/bin):
        // chown and friends live in /usr/sbin.
        return """
        set -e
        export PATH=/usr/bin:/bin:/usr/sbin:/sbin
        launchctl bootout system/\(FanControlFiles.helperLabel) 2>/dev/null || true
        mkdir -p /Library/PrivilegedHelperTools
        install -o root -g wheel -m 755 '\(helper)' '\(FanControlFiles.helperPath)'
        mkdir -p '\(folder)' '\(config)'
        chown root:wheel '\(folder)'
        chmod 755 '\(folder)'
        chown '\(user)':staff '\(config)'
        chmod 755 '\(config)'
        cat > '\(FanControlFiles.daemonPlist)' <<'PLIST'
        \(plist)
        PLIST
        chown root:wheel '\(FanControlFiles.daemonPlist)'
        chmod 644 '\(FanControlFiles.daemonPlist)'
        launchctl bootstrap system '\(FanControlFiles.daemonPlist)'
        """
    }

    /// Stopping the daemon hands the fans back to the Mac (its signal handler).
    nonisolated static var uninstallScript: String {
        """
        export PATH=/usr/bin:/bin:/usr/sbin:/sbin
        launchctl bootout system/\(FanControlFiles.helperLabel) 2>/dev/null || true
        rm -f '\(FanControlFiles.daemonPlist)' '\(FanControlFiles.helperPath)' '\(FanControlFiles.status.path)'
        """
    }
}

/// The "Vezérlés" part of the fan sheet.
struct FanControlSection: View {
    @Environment(AppModel.self) private var model
    @State private var control = FanControlModel()
    let fans: [FanInfo]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(L10n.pick("Vezérlés", "Control"), systemImage: "slider.horizontal.3")
                    .font(.headline)
                Spacer()
                statusText
            }
            if !control.installed {
                installCard
            } else {
                if control.helperOutdated {
                    HStack {
                        Text(L10n.pick("Újabb vezérlő érhető el az alkalmazásban.", "A newer helper is in the app."))
                            .foregroundStyle(.secondary)
                        Button(L10n.pick("Frissítés", "Update")) { control.install() }.disabled(control.busy)
                    }
                    .font(.callout)
                }
                profileSettings
                HStack(alignment: .top, spacing: 14) {
                    ForEach(Array(fans.enumerated()), id: \.element.id) { index, fan in
                        fanControl(index: index, fan: fan)
                    }
                }
                .opacity(control.activeProfile == .custom ? 1 : 0.55)
                curveSettings
                HStack {
                    Button(L10n.pick("Mindet vissza a Macnek", "Give all back to the Mac")) { control.releaseAll() }
                    Spacer()
                    Button(L10n.pick("Vezérlő eltávolítása", "Remove helper"), role: .destructive) {
                        control.uninstall()
                    }
                    .disabled(control.busy)
                }
                .font(.callout)
            }
            if let error = control.error {
                Text(error).font(.callout).foregroundStyle(.red)
            }
        }
        .task {
            control.load()
            while !Task.isCancelled {
                control.refresh()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    @ViewBuilder private var statusText: some View {
        if control.installed {
            if let status = control.status, control.helperRunning, status.overheat {
                Label(L10n.pick("Túlmelegedés: teljes fordulat", "Overheating: full speed"),
                      systemImage: "flame.fill")
                    .foregroundStyle(.red).font(.callout)
            } else if control.helperRunning {
                Text(L10n.pick("A vezérlő fut", "Helper running")).foregroundStyle(.secondary).font(.callout)
            } else {
                Text(L10n.pick("A vezérlő nem válaszol", "Helper not responding")).foregroundStyle(.orange).font(.callout)
            }
        }
    }

    private var profileSettings: some View {
        @Bindable var control = control
        return VStack(alignment: .leading, spacing: 8) {
            Picker("", selection: Binding(get: { control.config.profile }, set: { control.setProfile($0) })) {
                ForEach(FanControlConfig.Profile.allCases, id: \.self) { profile in
                    Text(profile.title).tag(profile)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .disabled(control.config.autoSwitch)
            Toggle(isOn: Binding(get: { control.config.autoSwitch },
                                 set: { control.config.autoSwitch = $0; control.scheduleSave() })) {
                Text(L10n.pick("Automatikus váltás töltő és akku szerint", "Switch by power source"))
            }
            if control.config.autoSwitch {
                HStack(spacing: 16) {
                    Picker(L10n.pick("Töltőn:", "On power:"), selection: Binding(
                        get: { control.config.acProfile },
                        set: { control.config.acProfile = $0; control.scheduleSave() })) {
                        ForEach(FanControlConfig.Profile.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .fixedSize()
                    Picker(L10n.pick("Akkuról:", "On battery:"), selection: Binding(
                        get: { control.config.batteryProfile },
                        set: { control.config.batteryProfile = $0; control.scheduleSave() })) {
                        ForEach(FanControlConfig.Profile.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .fixedSize()
                }
            }
            Text(control.activeProfile.explanation)
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.callout)
    }

    private var installCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.pick(
                "A ventilátorok kézi vagy saját automata vezérléséhez a Pulse egy kis háttérszolgáltatást telepít, mert a ventilátort csak rendszergazdai joggal lehet állítani. Ehhez egyszer meg kell adnod a jelszavadat. Ha valamelyik ventilátort „Rendszer” módban hagyod, azt továbbra is a Mac vezérli.",
                "To control the fans, Pulse installs a small background helper: only the administrator can set fan speeds, so it asks for your password once. Fans left on “System” stay under the Mac's control."))
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button(L10n.pick("Ventilátor-vezérlés bekapcsolása", "Enable fan control")) { control.install() }
                .disabled(control.busy || FanControlModel.bundledHelper == nil)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func fanControl(index: Int, fan: FanInfo) -> some View {
        let setting = control.fan(index)
        let low = fan.minRPM ?? 1000
        let high = max(fan.maxRPM ?? 6000, low + 100)
        let target = control.status.flatMap { index < $0.targets.count ? $0.targets[index] : nil }
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(fan.name).font(.headline)
                Spacer()
                if let target, control.helperRunning {
                    Text(L10n.pick("cél: ", "target: ") + model.settings.formatter.string(target, unit: .rpm))
                        .font(.callout).monospacedDigit().foregroundStyle(.secondary)
                }
            }
            Picker("", selection: Binding(
                get: { setting.mode },
                set: { mode in
                    var next = setting
                    next.mode = mode
                    if mode == .manual, next.manualRPM < low { next.manualRPM = fan.rpm.clamped(to: low...high) }
                    control.setFan(index, next)
                })) {
                Text(L10n.pick("Rendszer", "System")).tag(FanControlConfig.Mode.system)
                Text(L10n.pick("Automata", "Auto")).tag(FanControlConfig.Mode.auto)
                Text(L10n.pick("Kézi", "Manual")).tag(FanControlConfig.Mode.manual)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            switch setting.mode {
            case .system:
                Text(L10n.pick("A Mac saját vezérlése.", "The Mac's own control."))
                    .font(.callout).foregroundStyle(.secondary)
            case .auto:
                Text(L10n.pick("A Pulse a hőmérséklet szerint állítja, lent a görbe.",
                               "Pulse follows the temperature curve below."))
                    .font(.callout).foregroundStyle(.secondary)
            case .manual:
                VStack(alignment: .leading, spacing: 4) {
                    Slider(value: Binding(
                        get: { setting.manualRPM.clamped(to: low...high) },
                        set: { value in
                            var next = setting
                            next.manualRPM = (value / 50).rounded() * 50
                            control.setFan(index, next)
                        }), in: low...high)
                    Text(model.settings.formatter.string(setting.manualRPM.clamped(to: low...high), unit: .rpm))
                        .font(.callout).monospacedDigit()
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private var curveSettings: some View {
        @Bindable var control = control
        return VStack(alignment: .leading, spacing: 8) {
            Text(L10n.pick("Automata görbe és váltás", "Auto curve and ramp")).font(.subheadline.weight(.semibold))
            HStack(spacing: 24) {
                Stepper(value: Binding(get: { control.config.quietTemperature },
                                       set: { control.config.quietTemperature = $0; control.scheduleSave() }),
                        in: 30...90, step: 1) {
                    Text(L10n.pick("Csendes eddig: ", "Quiet up to: ") + "\(Int(control.config.quietTemperature)) °C")
                        .monospacedDigit()
                }
                Stepper(value: Binding(get: { control.config.fullTemperature },
                                       set: { control.config.fullTemperature = $0; control.scheduleSave() }),
                        in: (control.config.quietTemperature + 5)...100, step: 1) {
                    Text(L10n.pick("Teljes fordulat: ", "Full speed at: ") + "\(Int(control.config.fullTemperature)) °C")
                        .monospacedDigit()
                }
            }
            HStack {
                Text(L10n.pick("Váltás sebessége", "Ramp speed"))
                Slider(value: Binding(get: { control.config.rampRPMPerSecond },
                                      set: { control.config.rampRPMPerSecond = ($0 / 10).rounded() * 10; control.scheduleSave() }),
                       in: 30...400)
                    .frame(maxWidth: 220)
                Text("\(Int(control.config.rampRPMPerSecond)) RPM/s").monospacedDigit().foregroundStyle(.secondary)
            }
            Text(L10n.pick(
                "A fordulatszám fokozatosan változik, nem ugrik. A görbe a processzor és a videókártya simított hőmérsékletét követi (ezt használja a Mac is). Ha ez eléri a 98 °C-ot, a Pulse minden általa vezérelt ventilátort teljes fordulatra kapcsol, amíg vissza nem hűl 90 °C alá.",
                "Speeds change gradually. The curve follows the filtered CPU and GPU temperature (as the Mac does). At 98 °C every fan Pulse controls goes to full speed until it cools below 90 °C."))
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.callout)
    }
}

extension FanControlConfig.Profile {
    @MainActor var title: String {
        switch self {
        case .system: L10n.pick("Rendszer", "System")
        case .quiet: L10n.pick("Csendes", "Quiet")
        case .balanced: L10n.pick("Kiegyensúlyozott", "Balanced")
        case .full: L10n.pick("Teljes erő", "Full power")
        case .custom: L10n.pick("Egyéni", "Custom")
        }
    }

    @MainActor var symbol: String {
        switch self {
        case .system: "apple.logo"
        case .quiet: "leaf"
        case .balanced: "scalemass"
        case .full: "tornado"
        case .custom: "slider.horizontal.3"
        }
    }

    @MainActor var explanation: String {
        switch self {
        case .system: L10n.pick("A Mac vezérli a ventilátorokat, mint gyárilag.", "The Mac controls the fans, as shipped.")
        case .quiet: L10n.pick("Halk: 80 °C-ig a minimumon, teljes fordulat csak 98 °C-on, lassú váltással.",
                               "Quiet: minimum up to 80 °C, full speed only at 98 °C, slow ramp.")
        case .balanced: L10n.pick("Kiegyensúlyozott: 70 °C-tól gyorsul, 95 °C-on teljes fordulat.",
                                  "Balanced: speeds up from 70 °C, full speed at 95 °C.")
        case .full: L10n.pick("Teljes erő: mindkét ventilátor a maximumon, a leghűvösebb és leghangosabb.",
                              "Full power: every fan at its maximum, coolest and loudest.")
        case .custom: L10n.pick("Egyéni: lent ventilátoronként te állítod be.", "Custom: set each fan below.")
        }
    }
}
