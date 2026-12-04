#if os(macOS)
import Foundation
import Darwin
import IOKit
import IOKit.ps
import HarborCore

/// Samples CPU, memory, disk, network, temperature and battery.
///
/// Techniques follow exelban/stats (MIT): `host_processor_info` tick deltas,
/// `host_statistics64(HOST_VM_INFO64)`, `getifaddrs` `if_data` counters,
/// `kern.memorystatus_vm_pressure_level`, AppleSMC temperatures and IOPowerSources.
///
/// Sampling runs on a private utility queue only while at least one subscriber
/// exists, at the shortest interval any subscriber asked for (min 1 s), and only
/// while a dock is on screen and the user is present (`PollPolicy`, `.pause`):
/// stats are only ever shown in widgets. Slow sources are cached: disk capacity
/// for 60 s, battery for 30 s, SMC temperature for 5 s.
public final class SystemStatsService: SystemStatsProviding {
    private struct Subscriber { var interval: TimeInterval; var handler: (SystemSnapshot) -> Void }

    private let queue = DispatchQueue(label: "app.harbor.systemstats", qos: .utility)
    private let lock = NSLock()
    private var subscribers: [UUID: Subscriber] = [:]
    private lazy var poller = AdaptivePollTimer(queue: queue) { [weak self] in self?.sample() }
    private var activity: HarborSubscription?

    // Sampler state (queue-confined).
    private var previousTicks: [(UInt32, UInt32, UInt32, UInt32)] = []
    private var previousNet: (inBytes: UInt64, outBytes: UInt64, at: Date)?
    private var smc: SMCReader?
    private var smcTried = false
    private var lastTemperatureRead: Date = .distantPast
    private var cachedTemperature: Double?
    private var cachedDisk: (used: UInt64, total: UInt64, at: Date)?
    private var cachedBattery: (value: (level: Double, charging: Bool)?, at: Date)?
    private lazy var platform: SMCDecoding.Platform = SMCDecoding.platform(forBrand: Self.cpuBrand())

    private var _latest: SystemSnapshot?
    public var latest: SystemSnapshot? { lock.lock(); defer { lock.unlock() }; return _latest }

    public init() {
        activity = ActivityMonitor.shared.subscribe { [weak self] _ in self?.reschedule() }
    }

    public func subscribe(interval: TimeInterval, _ handler: @escaping (SystemSnapshot) -> Void) -> HarborSubscription {
        let id = UUID()
        lock.lock()
        subscribers[id] = Subscriber(interval: max(1, interval), handler: handler)
        let cached = _latest
        lock.unlock()
        if let cached { handler(cached) }
        SystemActivityObserver.shared.startIfNeeded()
        reschedule()
        return HarborSubscription { [weak self] in
            guard let self else { return }
            self.lock.lock(); self.subscribers[id] = nil; self.lock.unlock()
            self.reschedule()
        }
    }

    private func reschedule() {
        lock.lock()
        let fastest = subscribers.values.map(\.interval).min()
        let count = subscribers.count
        lock.unlock()
        queue.async { [weak self] in
            guard let self else { return }
            let wanted = fastest.flatMap {
                PollPolicy.interval(base: $0, subscribers: count, activity: ActivityMonitor.shared.state, whenHidden: .pause)
            }
            if wanted == nil {
                // Paused: the first sample after resuming has no baseline, so drop stale deltas.
                self.previousTicks = []; self.previousNet = nil
            }
            self.poller.set(interval: wanted)
        }
    }

    // MARK: - Sampling (on `queue`)

    private func sample() {
        let now = Date()
        let cpu = readCPU()
        let mem = readMemory()
        if cachedDisk.map({ now.timeIntervalSince($0.at) >= 60 }) ?? true {
            let d = readDisk(); cachedDisk = (d.used, d.total, now)
        }
        let disk = (used: cachedDisk?.used ?? 0, total: cachedDisk?.total ?? 0)
        let net = readNetwork(now: now)
        // SMC reads are comparatively slow; refresh temperature at most every 5 s.
        if now.timeIntervalSince(lastTemperatureRead) >= 5 {
            if !smcTried { smc = SMCReader(); smcTried = true }
            cachedTemperature = smc?.cpuTemperature(platform: platform)
            lastTemperatureRead = now
        }
        if cachedBattery.map({ now.timeIntervalSince($0.at) >= 30 }) ?? true {
            cachedBattery = (Self.readBattery(), now)
        }
        let battery = cachedBattery?.value
        let snapshot = SystemSnapshot(cpuUsage: cpu.average, perCoreUsage: cpu.perCore,
                                      memoryUsed: mem.used, memoryTotal: mem.total, memoryPressure: mem.pressure,
                                      diskUsed: disk.used, diskTotal: disk.total,
                                      networkInBytesPerSec: net.inRate, networkOutBytesPerSec: net.outRate,
                                      cpuTemperature: cachedTemperature, batteryLevel: battery?.level, isCharging: battery?.charging,
                                      timestamp: now)
        lock.lock()
        _latest = snapshot
        let handlers = subscribers.values.map(\.handler)
        lock.unlock()
        handlers.forEach { $0(snapshot) }
    }

    private func readCPU() -> (average: Double, perCore: [Double]) {
        var cpuCount: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        let result = host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &cpuCount, &info, &infoCount)
        guard result == KERN_SUCCESS, let info else { return (0, []) }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride))
        }
        var current: [(UInt32, UInt32, UInt32, UInt32)] = []
        current.reserveCapacity(Int(cpuCount))
        for i in 0..<Int(cpuCount) {
            let base = Int(CPU_STATE_MAX) * i
            current.append((UInt32(bitPattern: info[base + Int(CPU_STATE_USER)]),
                            UInt32(bitPattern: info[base + Int(CPU_STATE_SYSTEM)]),
                            UInt32(bitPattern: info[base + Int(CPU_STATE_IDLE)]),
                            UInt32(bitPattern: info[base + Int(CPU_STATE_NICE)])))
        }
        defer { previousTicks = current }
        guard previousTicks.count == current.count else { return (0, []) }
        let perCore: [Double] = zip(previousTicks, current).map { p, c in
            CPUUsageCalculator.usage(delta: CPUTicks(user: CPUUsageCalculator.wrappingDelta(p.0, c.0),
                                                     system: CPUUsageCalculator.wrappingDelta(p.1, c.1),
                                                     idle: CPUUsageCalculator.wrappingDelta(p.2, c.2),
                                                     nice: CPUUsageCalculator.wrappingDelta(p.3, c.3)))
        }
        let avg = perCore.isEmpty ? 0 : perCore.reduce(0, +) / Double(perCore.count)
        return (avg, perCore)
    }

    private func readMemory() -> (used: UInt64, total: UInt64, pressure: Double) {
        let total = ProcessInfo.processInfo.physicalMemory
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count) }
        }
        var used: UInt64 = 0
        if result == KERN_SUCCESS {
            let page = UInt64(vm_page_size)
            // Activity Monitor's "Memory Used" ≈ app memory + wired + compressed.
            let app = UInt64(stats.internal_page_count) &- min(UInt64(stats.purgeable_count), UInt64(stats.internal_page_count))
            used = (app + UInt64(stats.wire_count) + UInt64(stats.compressor_page_count)) * page
        }
        var level: Int32 = 0
        var size = MemoryLayout<Int32>.size
        let pressure: Double
        if sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 {
            switch level { case 4: pressure = 1; case 2: pressure = 0.66; default: pressure = 0.33 }
        } else { pressure = 0 }
        return (min(used, total), total, pressure)
    }

    private func readDisk() -> (used: UInt64, total: UInt64) {
        let url = URL(fileURLWithPath: "/")
        guard let values = try? url.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]),
              let total = values.volumeTotalCapacity, total > 0 else { return (0, 0) }
        let available = values.volumeAvailableCapacityForImportantUsage ?? 0
        let t = UInt64(total)
        let a = UInt64(max(0, available))
        return (t > a ? t - a : 0, t)
    }

    private func readNetwork(now: Date) -> (inRate: Double, outRate: Double) {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return (0, 0) }
        defer { freeifaddrs(ifaddr) }
        var inBytes: UInt64 = 0, outBytes: UInt64 = 0
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let p = cursor {
            let ifa = p.pointee
            if let addr = ifa.ifa_addr, addr.pointee.sa_family == UInt8(AF_LINK), let data = ifa.ifa_data {
                let name = String(cString: ifa.ifa_name)
                // Skip loopback and virtual tunnels so traffic isn't counted twice.
                if !name.hasPrefix("lo") && !name.hasPrefix("utun") && !name.hasPrefix("gif") && !name.hasPrefix("stf") {
                    let d = data.assumingMemoryBound(to: if_data.self).pointee
                    inBytes &+= UInt64(d.ifi_ibytes)
                    outBytes &+= UInt64(d.ifi_obytes)
                }
            }
            cursor = ifa.ifa_next
        }
        defer { previousNet = (inBytes, outBytes, now) }
        guard let prev = previousNet else { return (0, 0) }
        let dt = now.timeIntervalSince(prev.at)
        // Sums of 32-bit counters can go backwards on wrap; RateCalculator returns 0 then.
        return (RateCalculator.rate(previous: prev.inBytes, current: inBytes, interval: dt),
                RateCalculator.rate(previous: prev.outBytes, current: outBytes, interval: dt))
    }

    private static func readBattery() -> (level: Double, charging: Bool)? {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in list {
            guard let desc = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any],
                  (desc["Type"] as? String) == "InternalBattery" else { continue }
            let current = desc["Current Capacity"] as? Int ?? 0
            let maxCap = desc["Max Capacity"] as? Int ?? 100
            let charging = desc["Is Charging"] as? Bool ?? false
            return (maxCap > 0 ? Double(current) / Double(maxCap) : 0, charging)
        }
        return nil
    }

    private static func cpuBrand() -> String {
        var size = 0
        sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0)
        guard size > 0 else { return "" }
        var buffer = [CChar](repeating: 0, count: size)
        sysctlbyname("machdep.cpu.brand_string", &buffer, &size, nil, 0)
        return String(cString: buffer)
    }
}
#endif
