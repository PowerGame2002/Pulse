import Foundation
import Testing
@testable import PulseCore

// MARK: - SMC decoding

@Suite("SMC decoding")
struct SMCDecodingTests {
    @Test func fourCCRoundTrip() {
        #expect(FourCC.string(FourCC.code("TC0P")) == "TC0P")
        #expect(FourCC.code("ui8") == FourCC.code("ui8 "))
    }

    @Test func signedFixedPoint() {
        // sp78: 0x2A80 = 42.5 °C
        #expect(SMCDecoder.decode(type: "sp78", bytes: [0x2A, 0x80]) == 42.5)
        // Negative value: 0xFF00 = -1.0
        #expect(SMCDecoder.decode(type: "sp78", bytes: [0xFF, 0x00]) == -1.0)
        // sp87 (PSTR on Intel Macs): 7 fraction bits.
        #expect(SMCDecoder.decode(type: "sp87", bytes: [0x1A, 0x40]) == Double(0x1A40) / 128)
    }

    @Test func unsignedFixedPoint() {
        // fpe2: fan RPM, 0x4330 / 4 = 4300
        #expect(SMCDecoder.decode(type: "fpe2", bytes: [0x43, 0x30]) == 4300)
    }

    @Test func integersAndFloat() {
        #expect(SMCDecoder.decode(type: "ui8 ", bytes: [2]) == 2)
        #expect(SMCDecoder.decode(type: "ui16", bytes: [0x01, 0x00]) == 256)
        #expect(SMCDecoder.decode(type: "ui32", bytes: [0, 0, 0x01, 0x00]) == 256)
        #expect(SMCDecoder.decode(type: "si16", bytes: [0xFF, 0xFE]) == -2)
        let bits = Float(61.5).bitPattern
        let bytes = [UInt8(bits & 0xff), UInt8(bits >> 8 & 0xff), UInt8(bits >> 16 & 0xff), UInt8(bits >> 24)]
        #expect(SMCDecoder.decode(type: "flt ", bytes: bytes) == 61.5)
    }

    @Test func rejectsUnknownOrShort() {
        #expect(SMCDecoder.decode(type: "{fds", bytes: [1, 2, 3]) == nil)
        #expect(SMCDecoder.decode(type: "ui16", bytes: [1]) == nil)
        #expect(SMCDecoder.decode(type: "sp78", bytes: []) == nil)
    }

    @Test func coreKeys() {
        #expect(SMCCatalog.coreIndex(forKey: "TC1C") == 0)
        #expect(SMCCatalog.coreIndex(forKey: "TC4C") == 3)
        #expect(SMCCatalog.coreIndex(forKey: "TC0C") == nil)
        #expect(SMCCatalog.coreIndex(forKey: "TC0P") == nil)
    }
}

// MARK: - Providers' pure logic

@Suite("Provider arithmetic")
struct ProviderTests {
    @Test func cpuLoadFromTicks() {
        let old = CPUProvider.CoreTicks(user: 100, system: 50, idle: 850, nice: 0)
        let new = CPUProvider.CoreTicks(user: 200, system: 100, idle: 1700, nice: 0)
        #expect(CPUProvider.load(from: old, to: new) == 15)
        #expect(CPUProvider.load(from: old, to: old) == nil)
    }

    @Test func coreLabels() {
        #expect(CPUProvider.labels(levels: [], logical: 2) == ["Thread #0", "Thread #1"])
        #expect(CPUProvider.labels(levels: [2, 2], logical: 4) == ["E-Core #0", "E-Core #1", "P-Core #0", "P-Core #1"])
    }

    @Test func memoryMatchesActivityMonitor() {
        let pages = MemoryProvider.Pages(anonymous: 1000, purgeable: 100, wired: 300, compressed: 200,
                                         external: 400, free: 50, speculative: 10)
        let usage = MemoryProvider.usage(of: pages, pageSize: 4096)
        #expect(usage.app == 900 * 4096)
        #expect(usage.used == (900 + 300 + 200) * 4096)
        #expect(usage.cached == 500 * 4096)
    }

    @Test func batteryAppleSilicon() throws {
        // Apple silicon: CurrentCapacity / MaxCapacity are percentages.
        let state = try #require(BatteryProvider.state(from: [
            "CurrentCapacity": 80, "MaxCapacity": 100, "AppleRawCurrentCapacity": 4000,
            "AppleRawMaxCapacity": 5000, "DesignCapacity": 5500, "Voltage": 12_000,
            "InstantAmperage": NSNumber(value: UInt64(bitPattern: -1500)), "CycleCount": 120,
        ]))
        #expect(state.chargePercent == 80)
        #expect(abs((state.healthPercent ?? 0) - 90.909) < 0.01)
        #expect(state.amperage == -1.5)
        #expect(state.power == -18)
    }

    @Test func batteryIntel() throws {
        // Erik's MacBookPro11,3: mAh values directly in MaxCapacity.
        let state = try #require(BatteryProvider.state(from: [
            "CurrentCapacity": 2401, "MaxCapacity": 2401, "DesignCapacity": 8600, "Voltage": 12_550,
            "Amperage": 0, "Temperature": 3115, "TimeRemaining": 65535,
        ]))
        #expect(state.chargePercent == 100)
        #expect(abs((state.healthPercent ?? 0) - 27.92) < 0.01)
        #expect(state.temperature == 31.15)
        #expect(state.timeRemaining == nil)
    }

    @Test func rateMeter() {
        var meter = RateMeter()
        let start = Date(timeIntervalSince1970: 1000)
        #expect(meter.rate("a", value: 1000, at: start) == nil)
        #expect(meter.rate("a", value: 3000, at: start.addingTimeInterval(2)) == 1000)
        // Counter reset (interface went down): no negative rate.
        #expect(meter.rate("a", value: 10, at: start.addingTimeInterval(3)) == nil)
    }

    @Test func hiddenInterfaces() {
        #expect(NetworkProvider.isHidden("lo0"))
        #expect(NetworkProvider.isHidden("utun3"))
        #expect(NetworkProvider.isHidden("awdl0"))
        #expect(!NetworkProvider.isHidden("en0"))
    }

    @Test func hidClassification() {
        #expect(HIDTemperatureProvider.classify("pACC MTR Temp Sensor3")?.category == .cpu)
        #expect(HIDTemperatureProvider.classify("eACC MTR Temp Sensor0")?.parent == "ecores")
        #expect(HIDTemperatureProvider.classify("GPU MTR Temp Sensor1")?.category == .gpu)
        #expect(HIDTemperatureProvider.classify("NAND CH0 temp")?.category == .storage)
        #expect(HIDTemperatureProvider.classify("gas gauge battery")?.category == .battery)
        #expect(HIDTemperatureProvider.classify("PMU tcal") == nil)
    }

    @Test func driveIDs() {
        let drives = [
            StorageProvider.Drive(deviceID: "", name: "USB", bsdName: "disk4", isInternal: false,
                                  bytesRead: 1, bytesWritten: 1),
            StorageProvider.Drive(deviceID: "", name: "SSD", bsdName: "disk0", isInternal: true,
                                  bytesRead: 1, bytesWritten: 1),
        ]
        let assigned = StorageProvider.assignIDs(drives)
        #expect(assigned.first?.deviceID == DeviceIDs.storage)
        #expect(assigned.last?.deviceID == "storage.disk4")
    }

    @Test func cpuName() {
        #expect(SystemInfo.cleanCPUName("Intel(R) Core(TM) i7-4870HQ CPU @ 2.50GHz") == "Intel Core i7-4870HQ")
        #expect(SystemInfo.cleanCPUName("Apple M2 Pro") == "Apple M2 Pro")
    }
}

// MARK: - Model, history, formatting

@Suite("Model and formatting")
struct ModelTests {
    @Test func builderDropsDuplicatesAndNonFinite() {
        var builder = SampleBuilder()
        builder.add(Reading(deviceID: "cpu", key: "a", name: "A", kind: .load, unit: .percent, value: 1))
        builder.add(Reading(deviceID: "cpu", key: "a", name: "A", kind: .load, unit: .percent, value: 2))
        builder.add(Reading(deviceID: "cpu", key: "b", name: "B", kind: .load, unit: .percent, value: .nan))
        #expect(builder.readings.count == 1)
        #expect(builder.readings.first?.value == 1)
    }

    @Test func ringBufferOverwritesOldest() {
        var buffer = RingBuffer<Int>(capacity: 3)
        (1...5).forEach { buffer.append($0) }
        #expect(Array(buffer) == [3, 4, 5])
        #expect(buffer.last == 5)
        #expect(buffer.count == 3)
    }

    @Test func runningStats() {
        var stats = RunningStats()
        #expect(stats.average == nil)
        [10, 20, 30, .infinity].forEach { stats.add($0) }
        #expect(stats.min == 10)
        #expect(stats.max == 30)
        #expect(stats.average == 20)
    }

    @Test func formatting() {
        let celsius = ValueFormatter(scale: .celsius)
        #expect(celsius.string(72.4, unit: .celsius) == "72 °C")
        #expect(celsius.compact(72.6, unit: .celsius) == "73°")
        #expect(ValueFormatter(scale: .fahrenheit).string(100, unit: .celsius) == "212 °F")
        #expect(celsius.string(5.25, unit: .percent) == "5.3 %")
        #expect(celsius.string(0, unit: .percent) == "0 %")
        #expect(celsius.string(1536, unit: .bytes) == "1.50 KB")
        #expect(celsius.string(17_179_869_184, unit: .bytes) == "16.0 GB")
        #expect(celsius.string(36_864, unit: .bytesPerSecond) == "36.0 KB/s")
        #expect(celsius.string(125, unit: .minutes) == "2 h 5 min")
        #expect(celsius.string(-0.001, unit: .watts) == "0.00 W")
        #expect(celsius.string(.nan, unit: .watts) == "–")
    }

    @Test func heatLevels() {
        let thresholds = Thresholds(warm: 70, hot: 90)
        #expect(thresholds.level(for: 40, unit: .celsius, kind: .temperature) == .cool)
        #expect(thresholds.level(for: 60, unit: .celsius, kind: .temperature) == .normal)
        #expect(thresholds.level(for: 75, unit: .celsius, kind: .temperature) == .warm)
        #expect(thresholds.level(for: 95, unit: .celsius, kind: .temperature) == .hot)
        #expect(thresholds.level(for: 95, unit: .percent, kind: .battery) == .normal)
    }

    @Test @MainActor func storeKeepsStatsAndHistory() {
        let store = SensorStore()
        for (index, value) in [10.0, 30.0, 20.0].enumerated() {
            var builder = SampleBuilder()
            builder.add(Device(id: "cpu", name: "CPU", category: .cpu))
            builder.add(Reading(deviceID: "cpu", key: "t", name: "T", kind: .temperature, unit: .celsius,
                                value: value))
            store.apply(builder.build(at: Date(timeIntervalSince1970: Double(index))))
        }
        #expect(store.reading("cpu/t")?.value == 20)
        #expect(store.stats(for: "cpu/t").max == 30)
        #expect(store.history(for: "cpu/t").map(\.value) == [10, 30, 20])
        #expect(store.history(for: "cpu/t", last: 1).map(\.value) == [30, 20])
        store.resetStatistics()
        #expect(store.stats(for: "cpu/t").count == 0)
    }
}

// MARK: - CSV and crash watch

@Suite("Files and crash watch")
struct FileTests {
    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("pulse-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func csvEscaping() {
        #expect(CSVLogger.escape("plain") == "plain")
        #expect(CSVLogger.escape("a,b") == "\"a,b\"")
        #expect(CSVLogger.escape("say \"hi\"") == "\"say \"\"hi\"\"\"")
    }

    @Test func csvWritesHeaderAndRows() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let logger = try CSVLogger(directory: directory)
        var builder = SampleBuilder()
        builder.add(Reading(deviceID: "cpu", key: "t", name: "Core, #0", kind: .temperature, unit: .celsius,
                            value: 55.5))
        let devices = ["cpu": Device(id: "cpu", name: "CPU", category: .cpu)]
        try logger.write(builder.build(), devices: devices)
        try logger.write(builder.build(), devices: devices)
        let text = try String(contentsOf: logger.url, encoding: .utf8)
        let lines = text.split(separator: "\r\n")
        #expect(lines.count == 3)
        #expect(lines[0].contains("\"CPU - Core, #0 [°C]\""))
        #expect(lines[1].hasSuffix(",55.500"))
    }

    @Test func blackBoxRoundTrip() {
        let rows = [
            BlackBoxRow(time: Date(timeIntervalSince1970: 100), values: [.cpuTemperature: 70, .cpuLoad: 12.5]),
            BlackBoxRow(time: Date(timeIntervalSince1970: 101), values: [.cpuTemperature: 71]),
        ]
        let decoded = BlackBoxFile.decode(BlackBoxFile.encode(rows))
        #expect(decoded == rows)
    }

    @Test func blackBoxSessionPreservation() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let recorder = BlackBoxRecorder(directory: directory)
        #expect(recorder.beginSession(bootTime: nil) == nil)
        var builder = SampleBuilder()
        builder.add(Reading(deviceID: DeviceIDs.cpu, key: "load.total", name: "CPU Total", kind: .load,
                            unit: .percent, value: 42))
        recorder.record(builder.build(at: Date()))
        // Simulate a crash: no endSession, but the recorder flushed to disk.
        recorder.flushNow()
        // Pulse killed without a reboot: not an incident.
        #expect(BlackBoxRecorder(directory: directory).beginSession(bootTime: Date.distantPast) == nil)
        recorder.record(builder.build(at: Date()))
        recorder.flushNow()
        // The Mac rebooted after the last write: the black box is preserved.
        let next = BlackBoxRecorder(directory: directory)
        let preserved = try #require(next.beginSession(bootTime: Date().addingTimeInterval(60)))
        let rows = BlackBoxFile.decode(try String(contentsOf: preserved, encoding: .utf8))
        #expect(rows.first?.values[.cpuLoad] == 42)
        // A clean quit leaves nothing to preserve.
        next.endSession()
        #expect(BlackBoxRecorder(directory: directory).beginSession(bootTime: Date().addingTimeInterval(60)) == nil)
    }

    @Test func causeAnalysis() throws {
        let start = Date(timeIntervalSince1970: 0)
        let rows = (0..<60).map { second in
            BlackBoxRow(time: start.addingTimeInterval(Double(second)),
                        values: [.cpuTemperature: 97, .cpuLoad: 95, .fanSpeed: 6000, .memoryLoad: 50])
        }
        let summary = try #require(CauseAnalyzer.analyze(rows))
        #expect(summary.causes.contains(.cpuOverheat))
        #expect(summary.causes.contains(.heavyLoad))
        #expect(!summary.causes.contains(.memoryFull))
        #expect(summary.peak[.cpuTemperature] == 97)
    }

    @Test func diagnosticReportHeaders() {
        let url = URL(fileURLWithPath: "/tmp/x.ips")
        let crash = """
        {"app_name":"Safari","timestamp":"2026-12-18 10:41:07.00 +0100","bug_type":"309","name":"Safari"}
        {"exception":{"type":"EXC_BAD_ACCESS","signal":"SIGSEGV"}}
        """
        let report = DiagnosticReportScanner.parse(head: crash, url: url, modified: .distantPast)
        #expect(report?.kind == .appCrash)
        #expect(report?.process == "Safari")
        #expect(report?.summary == "EXC_BAD_ACCESS")
        #expect(report?.date == DiagnosticReportScanner.parseTimestamp("2026-12-18 10:41:07.00 +0100"))

        let panic = """
        {"bug_type":"210","timestamp":"2026-12-18 10:41:07.00 +0100"}
        {"panicString":"panic(cpu 2 caller 0xffffff): \\"watchdog timeout\\""}
        """
        let panicReport = DiagnosticReportScanner.parse(head: panic, url: url, modified: .distantPast)
        #expect(panicReport?.kind == .kernelPanic)
        #expect(panicReport?.summary?.hasPrefix("panic(cpu 2") == true)

        let other = "{\"bug_type\":\"211\"}"
        #expect(DiagnosticReportScanner.parse(head: other, url: url, modified: .distantPast) == nil)
    }
}


@Suite("Battery report and processes")
struct BatteryReportTests {
    private func state(max: Double, design: Double, cycles: Double) -> BatteryProvider.State {
        BatteryProvider.State(currentCapacity: max, maxCapacity: max, designCapacity: design, voltage: 12.5,
                              amperage: 0, cycleCount: cycles, designCycleCount: 1000, externalConnected: true)
    }

    @Test func parsesCellsAndFlagsAWornPack() {
        let properties: [String: Any] = [
            "BatteryData": ["CellVoltage": [4231, 4256, 4059], "Qmax": [6888, 6921, 7150], "Serial": "ABC"],
            "Manufacturer": "SMP", "DeviceName": "bq20z451", "PermanentFailureStatus": 0, "FullyCharged": true,
        ]
        let report = BatteryReport.report(state: state(max: 2401, design: 8600, cycles: 647), properties: properties,
                                          condition: "Service Recommended", adapter: ["Watts": 85])
        #expect(report.cellVoltages == [4.231, 4.256, 4.059])
        #expect(report.serial == "ABC")
        #expect(report.adapterWatts == 85)
        #expect(abs((report.healthPercent ?? 0) - 27.9) < 0.1)
        #expect(abs((report.cellImbalance ?? 0) - 0.197) < 0.001)
        #expect(report.cyclePercent == 64.7)
        #expect(report.verdict == .replace)
    }

    @Test func verdictFollowsHealthWhenMacOSIsSilent() {
        let fresh = BatteryReport(state: state(max: 8000, design: 8600, cycles: 50))
        let aging = BatteryReport(state: state(max: 6000, design: 8600, cycles: 500))
        let failed = BatteryReport(state: state(max: 8000, design: 8600, cycles: 50), permanentFailure: true)
        #expect(fresh.verdict == .good)
        #expect(aging.verdict == .aging)
        #expect(failed.verdict == .replace)
    }

    @Test func helpersFoldIntoTheirApp() {
        #expect(ProcessMonitor.outermostBundle(in: "/Applications/Google Chrome.app/Contents/Frameworks/X.framework/Helpers/Chrome Helper.app/Contents/MacOS/Chrome Helper") == "/Applications/Google Chrome.app")
        #expect(ProcessMonitor.outermostBundle(in: "/usr/libexec/trustd") == nil)
    }

    @Test func samplesOwnProcess() {
        let monitor = ProcessMonitor()
        _ = monitor.sample()
        let usages = monitor.sample()
        #expect(usages.contains { $0.pids.contains(ProcessInfo.processInfo.processIdentifier) })
    }
}

// MARK: - Fan control

@Suite("Fan control")
struct FanControlTests {
    let limits = [FanController.Limits(min: 2000, max: 6000), FanController.Limits(min: 2000, max: 5600)]

    @Test func encodeRoundTrips() {
        for (type, value) in [("fpe2", 2504.25), ("flt ", 3100.5), ("ui16", 3), ("ui8 ", 1)] {
            let bytes = SMCDecoder.encode(type: type, value: value)!
            #expect(SMCDecoder.decode(type: type, bytes: bytes) == value)
        }
        // Measured on a MacBookPro11,3: F0Mn reads 21c0 = 2160 RPM.
        #expect(SMCDecoder.encode(type: "fpe2", value: 2160) == [0x21, 0xc0])
    }

    @Test func systemFansAreLeftAlone() {
        var controller = FanController()
        let targets = controller.step(config: FanControlConfig(), temperature: 70, limits: limits,
                                      current: [2500, 2400], elapsed: 1)
        #expect(targets == [nil, nil])
    }

    @Test func manualRampsGradually() {
        var controller = FanController()
        let config = FanControlConfig(fans: [.init(mode: .manual, manualRPM: 5000)], rampRPMPerSecond: 100)
        var first = controller.step(config: config, temperature: 60, limits: limits, current: [2500, 2400], elapsed: 1)
        #expect(first[0] == 2600)
        #expect(first[1] == nil)
        for _ in 0..<40 {
            first = controller.step(config: config, temperature: 60, limits: limits, current: [2500, 2400], elapsed: 1)
        }
        #expect(first[0] == 5000)
    }

    @Test func manualIsClampedToTheFanRange() {
        var controller = FanController()
        let config = FanControlConfig(fans: [.init(mode: .manual, manualRPM: 9000)], rampRPMPerSecond: 1000)
        var target: Double?
        for _ in 0..<10 {
            target = controller.step(config: config, temperature: 60, limits: limits, current: [5900, 0], elapsed: 1)[0]
        }
        #expect(target == 6000)
    }

    @Test func autoFollowsTheCurve() {
        var controller = FanController()
        let config = FanControlConfig(fans: [.init(mode: .auto), .init(mode: .auto)],
                                      quietTemperature: 50, fullTemperature: 90, rampRPMPerSecond: 1000)
        var targets: [Double?] = []
        for _ in 0..<10 {
            targets = controller.step(config: config, temperature: 70, limits: limits, current: [2000, 2000], elapsed: 1)
        }
        #expect(targets[0] == 4000)
        #expect(targets[1] == 3800)
        // No temperature: the Mac takes over rather than a guess.
        #expect(controller.step(config: config, temperature: nil, limits: limits, current: [4000, 3800], elapsed: 1) == [nil, nil])
    }

    @Test func overheatForcesFullSpeedFastAndReleases() {
        var controller = FanController()
        let config = FanControlConfig(fans: [.init(mode: .manual, manualRPM: 2000)], rampRPMPerSecond: 50)
        _ = controller.step(config: config, temperature: 60, limits: limits, current: [2000, 2000], elapsed: 1)
        let hot = controller.step(config: config, temperature: 99, limits: limits, current: [2000, 2000], elapsed: 1)
        #expect(controller.overheat)
        #expect(hot[0] == 2600)
        _ = controller.step(config: config, temperature: 93, limits: limits, current: [2600, 2000], elapsed: 1)
        #expect(controller.overheat)
        _ = controller.step(config: config, temperature: 80, limits: limits, current: [3200, 2000], elapsed: 1)
        #expect(!controller.overheat)
    }

    @Test func configRoundTripsAndSanitizes() throws {
        let config = FanControlConfig(fans: [.init(mode: .auto), .init(mode: .manual, manualRPM: 3000)],
                                      quietTemperature: 10, fullTemperature: 200, rampRPMPerSecond: 0)
        let decoded = try JSONDecoder().decode(FanControlConfig.self, from: JSONEncoder().encode(config))
        #expect(decoded == config)
        let safe = config.sanitized()
        #expect(safe.quietTemperature == 30)
        #expect(safe.fullTemperature == 100)
        #expect(safe.rampRPMPerSecond == 20)
    }

    @Test func profilesResolvePerFan() {
        var config = FanControlConfig(fans: [.init(mode: .manual, manualRPM: 3000)])
        #expect(config.resolved(onAC: true, fanCount: 2).fans == [.init(mode: .manual, manualRPM: 3000)])
        config.profile = .quiet
        let quiet = config.resolved(onAC: true, fanCount: 2)
        #expect(quiet.fans.map(\.mode) == [.auto, .auto])
        #expect(quiet.quietTemperature == 80)
        config.profile = .full
        var controller = FanController()
        var targets: [Double?] = []
        for _ in 0..<30 {
            targets = controller.step(config: config.resolved(onAC: true, fanCount: 2), temperature: 60,
                                      limits: limits, current: [2000, 2000], elapsed: 1)
        }
        #expect(targets == [6000, 5600])
    }

    @Test func autoSwitchFollowsThePowerSource() {
        var config = FanControlConfig()
        config.autoSwitch = true
        config.acProfile = .full
        config.batteryProfile = .system
        #expect(config.activeProfile(onAC: true) == .full)
        #expect(config.resolved(onAC: false, fanCount: 2).fans.map(\.mode) == [.system, .system])
    }

    @Test func oldConfigsStillDecode() throws {
        let old = #"{"fans":[{"mode":"auto","manualRPM":0}],"quietTemperature":60,"fullTemperature":90,"rampRPMPerSecond":80}"#
        let config = try JSONDecoder().decode(FanControlConfig.self, from: Data(old.utf8))
        #expect(config.profile == .custom)
        #expect(config.quietTemperature == 60)
    }
}


@Suite("Fast number formatting")
struct FastFormattingTests {
    @Test func fixedMatchesPrintf() {
        let values: [Double] = [0, 0.004, 0.005, 1, 9.995, 12.345, 99.95, 1234.5, -3.14159, -0.001, 6155]
        for value in values {
            for decimals in 0...3 {
                let expected = String(format: "%.\(decimals)f", locale: Locale(identifier: "en_US_POSIX"),
                                      (value * pow(10, Double(decimals))).rounded() / pow(10, Double(decimals)))
                    .replacingOccurrences(of: "-0.000", with: "0.000")
                let got = ValueFormatter.number(value, decimals: decimals)
                #expect(got == expected.replacingOccurrences(of: "^-0(\\.0*)?$", with: "0$1", options: .regularExpression),
                        "\(value) \(decimals)")
            }
        }
    }

    @Test func blackBoxLine() {
        let row = BlackBoxRow(time: Date(timeIntervalSince1970: 100), values: [.cpuTemperature: 71.256, .cpuLoad: -0.004])
        let line = BlackBoxFile.line(row)
        #expect(line.hasPrefix("100,"))
        #expect(line.contains("71.26"))
        #expect(!line.contains("-0.00"))
        #expect(BlackBoxFile.decode(BlackBoxFile.header + "\n" + line + "\n").first?.values[.cpuTemperature] == 71.26)
    }
}
