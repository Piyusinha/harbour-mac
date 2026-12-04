import Foundation

/// Raw per-core CPU tick counters (user, system, idle, nice), as returned by
/// `host_processor_info(PROCESSOR_CPU_LOAD_INFO)`.
///
/// Approach follows exelban/stats (MIT): usage is the share of non-idle ticks
/// between two samples.
public struct CPUTicks: Equatable, Sendable {
    public var user: UInt64
    public var system: UInt64
    public var idle: UInt64
    public var nice: UInt64
    public init(user: UInt64, system: UInt64, idle: UInt64, nice: UInt64) {
        self.user = user; self.system = system; self.idle = idle; self.nice = nice
    }
    public var total: UInt64 { user &+ system &+ idle &+ nice }
}

public enum CPUUsageCalculator {
    /// Usage of one core between two samples, 0...1. Counter wrap-around or a
    /// zero interval yields 0.
    public static func usage(previous: CPUTicks, current: CPUTicks) -> Double {
        guard current.total > previous.total, current.idle >= previous.idle else { return 0 }
        let total = Double(current.total - previous.total)
        let idle = Double(current.idle - previous.idle)
        return ((total - idle) / total).clamped(to: 0...1)
    }

    /// Usage from already-subtracted tick deltas (the platform layer subtracts
    /// raw 32-bit counters with wrapping arithmetic first).
    public static func usage(delta: CPUTicks) -> Double {
        guard delta.total > 0 else { return 0 }
        return (Double(delta.total - delta.idle) / Double(delta.total)).clamped(to: 0...1)
    }

    /// Delta between two raw 32-bit counters, tolerating one wrap-around.
    public static func wrappingDelta(_ previous: UInt32, _ current: UInt32) -> UInt64 { UInt64(current &- previous) }

    /// Per-core usage plus the average. Mismatched core counts (hot-plug) → empty.
    public static func usage(previous: [CPUTicks], current: [CPUTicks]) -> (average: Double, perCore: [Double]) {
        guard previous.count == current.count, !current.isEmpty else { return (0, []) }
        let per = zip(previous, current).map { usage(previous: $0, current: $1) }
        return (per.reduce(0, +) / Double(per.count), per)
    }
}

/// Turns two cumulative byte counters into a per-second rate.
public enum RateCalculator {
    public static func rate(previous: UInt64, current: UInt64, interval: TimeInterval) -> Double {
        guard interval > 0, current >= previous else { return 0 }
        return Double(current - previous) / interval
    }

    /// Rate for 32-bit interface counters (`if_data.ifi_ibytes`) which wrap at 4 GiB.
    public static func rate32(previous: UInt32, current: UInt32, interval: TimeInterval) -> Double {
        guard interval > 0 else { return 0 }
        return Double(current &- previous) / interval
    }
}

/// Fixed-size ring of recent values for sparklines.
public struct SampleHistory: Equatable, Sendable {
    public private(set) var values: [Double] = []
    public let capacity: Int
    public init(capacity: Int = 30) { self.capacity = Swift.max(1, capacity) }
    public mutating func append(_ v: Double) {
        values.append(v)
        if values.count > capacity { values.removeFirst(values.count - capacity) }
    }
    public var peak: Double { values.max() ?? 0 }
}

/// SMC temperature decoding helpers. Keys and data types follow exelban/stats (MIT).
public enum SMCDecoding {
    /// Decodes an SMC value by its 4-char data type.
    /// - `sp78`: signed 7.8 fixed point (big endian)
    /// - `flt `: little-endian Float32 (Apple Silicon)
    /// - `fpe2`: unsigned 14.2 fixed point
    public static func decode(dataType: String, bytes: [UInt8]) -> Double? {
        switch dataType {
        case "sp78":
            guard bytes.count >= 2 else { return nil }
            let raw = Int16(bitPattern: UInt16(bytes[0]) << 8 | UInt16(bytes[1]))
            return Double(raw) / 256.0
        case "flt ":
            guard bytes.count >= 4 else { return nil }
            let bits = UInt32(bytes[0]) | UInt32(bytes[1]) << 8 | UInt32(bytes[2]) << 16 | UInt32(bytes[3]) << 24
            return Double(Float(bitPattern: bits))
        case "fpe2":
            guard bytes.count >= 2 else { return nil }
            return Double(UInt16(bytes[0]) << 6 | UInt16(bytes[1]) >> 2)
        case "ui8 ":
            return bytes.first.map(Double.init)
        default:
            return nil
        }
    }

    /// Four-char code to UInt32 (e.g. "TC0P").
    public static func fourCC(_ s: String) -> UInt32 {
        s.utf8.prefix(4).reduce(0) { ($0 << 8) | UInt32($1) }
    }

    /// Averages plausible readings (0 < t < 110 °C), ignoring sensor noise.
    public static func averageTemperature(_ readings: [Double]) -> Double? {
        let valid = readings.filter { $0 > 0 && $0 < 110 }
        guard !valid.isEmpty else { return nil }
        return valid.reduce(0, +) / Double(valid.count)
    }

    /// CPU temperature keys by platform (from exelban/stats Modules/CPU/readers.swift).
    public enum Platform: Sendable { case intel, m1, m2, m3, m4, m5, m6 }

    public static func cpuTemperatureKeys(for platform: Platform) -> [String] {
        switch platform {
        case .intel: return ["TC0P", "TC0D", "TC0E", "TC0F", "TC1C", "TC2C"]
        case .m1: return ["Tp09", "Tp0T", "Tp01", "Tp05", "Tp0D", "Tp0H", "Tp0L", "Tp0P", "Tp0X", "Tp0b"]
        case .m2: return ["Tp1h", "Tp1t", "Tp1p", "Tp1l", "Tp01", "Tp05", "Tp09", "Tp0D", "Tp0X", "Tp0b", "Tp0f", "Tp0j"]
        case .m3: return ["Te05", "Te0L", "Te0P", "Te0S", "Tf04", "Tf09", "Tf0A", "Tf0B", "Tf0D", "Tf0E", "Tf44", "Tf49", "Tf4A", "Tf4B", "Tf4D", "Tf4E"]
        case .m4: return ["Te05", "Te09", "Te0H", "Te0S", "Tp01", "Tp05", "Tp09", "Tp0D", "Tp0V", "Tp0Y", "Tp0b", "Tp0e"]
        case .m5: return ["Tp00", "Tp04", "Tp08", "Tp0C", "Tp0G", "Tp0K", "Tp0O", "Tp0R", "Tp0U", "Tp0X", "Tp0a", "Tp0d", "Tp0g", "Tp0j", "Tp0m", "Tp0p", "Tp0u", "Tp0y"]
        case .m6: return ["Tp0j", "Tp0g", "Tp09", "Tp07", "Tp0m", "Tp0L", "Tp0I", "Tp0d", "Tp0E", "Tp0G", "Tp0b", "Tp05", "Te07", "Te08", "Te09", "Te0c", "Te0h", "Te0i"]
        }
    }

    /// Maps a CPU brand string ("Apple M2 Pro", "Intel(R) Core...") to a platform.
    public static func platform(forBrand brand: String) -> Platform {
        let b = brand.lowercased()
        if b.contains("intel") { return .intel }
        if b.contains("m6") { return .m6 }
        if b.contains("m5") { return .m5 }
        if b.contains("m4") { return .m4 }
        if b.contains("m3") { return .m3 }
        if b.contains("m2") { return .m2 }
        return .m1
    }
}
