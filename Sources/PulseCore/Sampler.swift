import Foundation

/// Runs every provider on a private serial queue at a fixed interval and
/// hands each finished `Sample` to the caller.
///
/// Providers are created on the queue and only ever touched there, which is
/// what makes them safe without locks.
public final class Sampler: @unchecked Sendable {
    private let queue = DispatchQueue(label: "app.pulse.sampler", qos: .utility)
    private var timer: DispatchSourceTimer?
    private var providers: [SensorProvider] = []
    private var interval: TimeInterval
    /// Live passes per interval: the numbers on screen follow each sensor
    /// several times a second, while charts, statistics and logs keep one
    /// point per interval (every `livePasses`th pass is a full one).
    private let livePasses: Int
    private var passCount = 0
    private let onSample: @Sendable (Sample, Bool) -> Void

    public init(interval: TimeInterval = 1, livePasses: Int = 4,
                onSample: @escaping @Sendable (_ sample: Sample, _ full: Bool) -> Void) {
        self.interval = interval
        self.livePasses = max(1, livePasses)
        self.onSample = onSample
    }

    private var passInterval: TimeInterval { interval / Double(livePasses) }

    /// The default provider set for this Mac.
    public static func makeProviders() -> [SensorProvider] {
        var providers: [SensorProvider] = [CPUProvider(), MemoryProvider(), GPUProvider()]
        let hid = SystemInfo.isAppleSilicon ? HIDTemperatureProvider() : nil
        if let hid { providers.append(hid) }
        if let smc = SMCProvider(includeTemperatures: hid == nil) { providers.append(smc) }
        providers.append(StorageProvider())
        if let battery = BatteryProvider() { providers.append(battery) }
        providers.append(NetworkProvider())
        return providers
    }

    public func start() {
        queue.async { [self] in
            guard timer == nil else { return }
            providers = Self.makeProviders()
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now(), repeating: passInterval, leeway: .milliseconds(20))
            timer.setEventHandler { [weak self] in self?.tick() }
            self.timer = timer
            timer.resume()
        }
    }

    public func stop() {
        queue.async { [self] in
            timer?.cancel()
            timer = nil
        }
    }

    public func setInterval(_ seconds: TimeInterval) {
        queue.async { [self] in
            interval = max(0.5, seconds)
            timer?.schedule(deadline: .now() + passInterval, repeating: passInterval, leeway: .milliseconds(20))
        }
    }

    /// One synchronous pass, used by `--dump` and tests.
    public static func sampleOnce(warmup: TimeInterval = 1) -> Sample {
        let providers = makeProviders()
        var first = SampleBuilder()
        let start = Date()
        providers.forEach { $0.sample(into: &first, at: start) }
        Thread.sleep(forTimeInterval: warmup)
        return pass(providers, at: Date())
    }

    private func tick() {
        let full = passCount % livePasses == 0
        passCount &+= 1
        onSample(Self.pass(providers, at: Date()), full)
    }

    private static func pass(_ providers: [SensorProvider], at date: Date) -> Sample {
        var builder = SampleBuilder()
        for provider in providers {
            provider.sample(into: &builder, at: date)
        }
        // Every reading needs a device row, even if only the SMC knew about it.
        let known = Set(builder.devices.map(\.id))
        for id in Set(builder.readings.map(\.deviceID)) where !known.contains(id) {
            builder.add(DeviceIDs.fallbackDevice(for: id))
        }
        return builder.build(at: date)
    }
}
