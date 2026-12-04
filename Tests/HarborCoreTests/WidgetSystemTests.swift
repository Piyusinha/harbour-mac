import XCTest
@testable import HarborCore

final class WidgetSystemTests: XCTestCase {
    func testCPUUsage() {
        let a = CPUTicks(user: 100, system: 50, idle: 850, nice: 0)
        let b = CPUTicks(user: 150, system: 75, idle: 1025, nice: 0)
        XCTAssertEqual(CPUUsageCalculator.usage(previous: a, current: b), 0.3, accuracy: 1e-9)
        XCTAssertEqual(CPUUsageCalculator.usage(previous: b, current: a), 0)   // wrap-around
        XCTAssertEqual(CPUUsageCalculator.usage(previous: a, current: a), 0)   // no interval
        let r = CPUUsageCalculator.usage(previous: [a, a], current: [b, a])
        XCTAssertEqual(r.average, 0.15, accuracy: 1e-9)
        XCTAssertEqual(r.perCore.count, 2)
        XCTAssertEqual(CPUUsageCalculator.usage(previous: [a], current: [a, b]).perCore, [])
    }

    func testWrapping() {
        XCTAssertEqual(CPUUsageCalculator.wrappingDelta(UInt32.max - 1, 3), 5)
        XCTAssertEqual(CPUUsageCalculator.usage(delta: CPUTicks(user: 30, system: 10, idle: 60, nice: 0)), 0.4, accuracy: 1e-9)
        XCTAssertEqual(CPUUsageCalculator.usage(delta: CPUTicks(user: 0, system: 0, idle: 0, nice: 0)), 0)
        XCTAssertEqual(RateCalculator.rate32(previous: UInt32.max, current: 999, interval: 1), 1000)
    }

    func testRate() {
        XCTAssertEqual(RateCalculator.rate(previous: 1000, current: 3000, interval: 2), 1000)
        XCTAssertEqual(RateCalculator.rate(previous: 3000, current: 1000, interval: 2), 0)
        XCTAssertEqual(RateCalculator.rate(previous: 0, current: 10, interval: 0), 0)
    }

    func testHistory() {
        var h = SampleHistory(capacity: 3)
        [1, 2, 3, 4].forEach { h.append(Double($0)) }
        XCTAssertEqual(h.values, [2, 3, 4])
        XCTAssertEqual(h.peak, 4)
    }

    func testSMCDecoding() {
        XCTAssertEqual(SMCDecoding.decode(dataType: "sp78", bytes: [0x2F, 0x80]) ?? 0, 47.5, accuracy: 1e-9)
        let f: Float = 52.25
        let bits = f.bitPattern
        let le = [UInt8(bits & 0xFF), UInt8((bits >> 8) & 0xFF), UInt8((bits >> 16) & 0xFF), UInt8(bits >> 24)]
        XCTAssertEqual(SMCDecoding.decode(dataType: "flt ", bytes: le) ?? 0, 52.25, accuracy: 1e-6)
        XCTAssertNil(SMCDecoding.decode(dataType: "sp78", bytes: [1]))
        XCTAssertNil(SMCDecoding.decode(dataType: "????", bytes: [1, 2]))
        XCTAssertEqual(SMCDecoding.fourCC("TC0P"), 0x54433050)
        XCTAssertEqual(SMCDecoding.averageTemperature([40, 50, 0, 130]), 45)
        XCTAssertNil(SMCDecoding.averageTemperature([]))
        XCTAssertEqual(SMCDecoding.platform(forBrand: "Apple M2 Pro"), .m2)
        XCTAssertEqual(SMCDecoding.platform(forBrand: "Intel(R) Core(TM) i9"), .intel)
        XCTAssertFalse(SMCDecoding.cpuTemperatureKeys(for: .m3).isEmpty)
    }

    func testFormatters() {
        XCTAssertEqual(WidgetFormat.bytes(512), "512 B")
        XCTAssertEqual(WidgetFormat.bytes(11_400_000_000), "11 GB")
        XCTAssertEqual(WidgetFormat.bytes(1_200_000), "1.2 MB")
        XCTAssertEqual(WidgetFormat.rate(1_200_000), "1.2 MB/s")
        XCTAssertEqual(WidgetFormat.rate(220_000), "220 KB/s")
        XCTAssertEqual(WidgetFormat.rate(10), "0 KB/s")
        XCTAssertEqual(WidgetFormat.temperature(47.4), "47°")
        XCTAssertEqual(WidgetFormat.temperature(100, unit: .fahrenheit, showUnit: true), "212°F")
        XCTAssertEqual(WidgetFormat.degrees(-0.3), "0°")
        XCTAssertEqual(WidgetFormat.percent(0.164), "16%")
        XCTAssertEqual(WidgetFormat.percent(2), "100%")
        XCTAssertEqual(WidgetFormat.duration(238), "3:58")
        XCTAssertEqual(WidgetFormat.duration(3725), "1:02:05")
        XCTAssertEqual(WidgetFormat.duration(-.infinity), "0:00")
    }
}
