// PulseFanHelper: the root daemon that drives the fans for Pulse.
//
// Installed by the app (once, with the administrator password) as the
// LaunchDaemon app.pulse.fanhelper. Every second it reads the config the
// app writes, takes the hottest CPU/GPU temperature, and steps each fan's
// target toward what the config asks for, gradually. Fans set to "system"
// are left to the Mac. On exit, and on any start, it hands every fan back
// to the Mac first, so a crash never leaves a fan pinned.
import CPulseSystem
import Foundation
import IOKit.ps
import PulseCore

enum PowerSource {
    /// True on the power adapter (and on desktops without a battery).
    static func onAC() -> Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String? else { return true }
        return type == kIOPMACPowerKey
    }
}

setvbuf(stdout, nil, _IOLBF, 0)

func log(_ message: String) {
    print("\(ISO8601DateFormatter().string(from: Date())) \(message)")
}

guard getuid() == 0 else {
    log("must run as root")
    exit(1)
}
guard let smc = SMC() else {
    log("no SMC")
    exit(1)
}

let fanCount = Int(smc.number("FNum") ?? 0)
guard fanCount > 0 else {
    log("no fans")
    exit(0)
}
// Apple silicon has a mode key per fan; Intel Macs have one bitmask, FS!.
let perFanMode = smc.read("F0Md") != nil
let hasTestMode = smc.read("Ftst") != nil
// The filtered die readings (TC0E/TC0F) are what Apple's own control
// follows: the per-core and PECI values jump 20 °C within a second, which
// would make the fans hunt. Raw ones only when no filtered key exists.
let filteredKeys = ["TC0E", "TC0F", "TG0D", "TG0P"].filter { smc.read($0) != nil }
let temperatureKeys = filteredKeys.contains { $0.hasPrefix("TC") }
    ? filteredKeys
    : (["TC0D", "TC0H", "TCXC", "TC0P"].filter { smc.read($0) != nil } + filteredKeys)

func limits() -> [FanController.Limits] {
    (0..<fanCount).map { index in
        let low = smc.number("F\(index)Mn") ?? 1000
        let high = smc.number("F\(index)Mx") ?? 6000
        return FanController.Limits(min: low, max: max(high, low + 1))
    }
}

func hottest() -> Double? {
    var values = temperatureKeys.compactMap { smc.number($0) }.filter { $0 > 5 && $0 < 130 }
    if values.isEmpty, let sensors = pulse_hid_copy_temperatures() as? [[String: Any]] {
        values = sensors.compactMap { $0["value"] as? Double }.filter { $0 > 5 && $0 < 130 }
    }
    return values.max()
}

var forced = Set<Int>()
var written: [Int: Double] = [:]

func setForced(_ index: Int, _ on: Bool) {
    if perFanMode {
        if on, hasTestMode { smc.write("Ftst", number: 1) }
        smc.write("F\(index)Md", number: on ? 1 : 0)
    } else {
        let mask = Int(smc.number("FS! ") ?? 0)
        let next = on ? mask | (1 << index) : mask & ~(1 << index)
        smc.write("FS! ", number: Double(next))
    }
    if on { forced.insert(index) } else { forced.remove(index); written[index] = nil }
}

func releaseAll() {
    for index in 0..<fanCount { setForced(index, false) }
    if !perFanMode { smc.write("FS! ", number: 0) }
    if perFanMode, hasTestMode { smc.write("Ftst", number: 0) }
}

func writeStatus(_ status: FanControlStatus) {
    guard let data = try? JSONEncoder().encode(status) else { return }
    try? data.write(to: FanControlFiles.status, options: .atomic)
    chmod(FanControlFiles.status.path, 0o644)
}

var signalSources: [DispatchSourceSignal] = []
releaseAll()
log("started: \(fanCount) fans, \(perFanMode ? "per-fan mode keys" : "FS! bitmask"), temperatures \(temperatureKeys)")

for signalNumber in [SIGTERM, SIGINT, SIGHUP] {
    signal(signalNumber, SIG_IGN)
    let source = DispatchSource.makeSignalSource(signal: signalNumber, queue: .main)
    source.setEventHandler {
        releaseAll()
        writeStatus(FanControlStatus(time: Date(), targets: Array(repeating: nil, count: fanCount),
                                     temperature: nil, overheat: false))
        log("stopped: fans back to the Mac")
        exit(0)
    }
    source.resume()
    signalSources.append(source)
}

var controller = FanController()
var last = Date()
let fanLimits = limits()

let timer = DispatchSource.makeTimerSource(queue: .main)
timer.schedule(deadline: .now(), repeating: 1.0, leeway: .milliseconds(100))
timer.setEventHandler {
    let now = Date()
    let elapsed = now.timeIntervalSince(last)
    last = now
    let onAC = PowerSource.onAC()
    let config = (FanControlFiles.loadConfig() ?? FanControlConfig()).resolved(onAC: onAC, fanCount: fanCount)
    let temperature = hottest()
    let current = (0..<fanCount).map { smc.number("F\($0)Ac") ?? 0 }
    let wasOverheat = controller.overheat
    let targets = controller.step(config: config, temperature: temperature, limits: fanLimits,
                                  current: current, elapsed: elapsed)
    if controller.overheat != wasOverheat {
        log(controller.overheat ? "overheat guard on (\(temperature ?? 0) °C)" : "overheat guard off")
    }
    for (index, target) in targets.enumerated() {
        guard let target else {
            if forced.contains(index) { setForced(index, false) }
            continue
        }
        if !forced.contains(index) { setForced(index, true) }
        if let previous = written[index], abs(previous - target) < 10 { continue }
        if smc.write("F\(index)Tg", number: target) {
            written[index] = target
        } else {
            log("could not write F\(index)Tg")
        }
    }
    writeStatus(FanControlStatus(time: now, targets: targets, temperature: temperature,
                                 overheat: controller.overheat, onAC: onAC))
}
timer.resume()
dispatchMain()
