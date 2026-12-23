import Darwin
import XCTest
@testable import MenuStatCore

final class CPUCollectorTests: XCTestCase {
    private let host = FakeHost()
    private let time = FakeTimeSource()

    private func makeCollector(coreTypes: [CPUCoreType] = []) -> CPUCollector {
        CPUCollector(host: host, time: time, coreTypes: coreTypes)
    }

    private func core(user: UInt32 = 0, system: UInt32 = 0, idle: UInt32 = 0, nice: UInt32 = 0) -> CoreTicks {
        CoreTicks(user: user, system: system, idle: idle, nice: nice)
    }

    func testFirstSampleIsWarming() {
        host.ticks = .success([core(user: 500, idle: 500)])

        let metric = makeCollector().sample()

        XCTAssertTrue(metric.isWarming)
        XCTAssertNil(metric.value)
        XCTAssertEqual(metric.updatedAt, time.wall)
    }

    func testSecondSampleDerivesTotalsAndCoresFromOneRead() throws {
        let collector = makeCollector()
        host.ticks = .success([core(user: 100, system: 100, idle: 100, nice: 100), core()])
        _ = collector.sample()
        host.ticks = .success([core(user: 160, system: 120, idle: 120, nice: 100), core(idle: 90, nice: 10)])

        let cpu = try XCTUnwrap(collector.sample().value)

        XCTAssertEqual(cpu.total, 0.45, accuracy: 1e-9)
        XCTAssertEqual(cpu.user, 0.30, accuracy: 1e-9)
        XCTAssertEqual(cpu.system, 0.10, accuracy: 1e-9)
        XCTAssertEqual(cpu.idle, 0.55, accuracy: 1e-9)
        XCTAssertEqual(cpu.nice, 0.05, accuracy: 1e-9)
        XCTAssertEqual(cpu.perCore, [0.8, 0.1])
        XCTAssertEqual(cpu.busiestCore, 0.8)
    }

    func testDecodesCountersAboveInt32Max() {
        let raw: [integer_t] = [
            integer_t(bitPattern: 0x8000_0000), integer_t(bitPattern: 0x9000_0000),
            integer_t(bitPattern: 0xFFFF_FFFF), 7,
            1, 2, 3, 4
        ]

        let ticks = raw.withUnsafeBufferPointer(LiveHostStatistics.decodeCoreTicks)

        XCTAssertEqual(ticks, [
            core(user: 0x8000_0000, system: 0x9000_0000, idle: .max, nice: 7),
            core(user: 1, system: 2, idle: 3, nice: 4)
        ])
    }

    func testDeltaAcrossInt32MaxAndCounterWraparound() throws {
        let collector = makeCollector()
        let signedLimit = UInt32(Int32.max)
        host.ticks = .success([core(user: signedLimit - 9, idle: UInt32.max - 29)])
        _ = collector.sample()
        host.ticks = .success([core(user: signedLimit + 11, idle: 50)])

        let cpu = try XCTUnwrap(collector.sample().value)

        XCTAssertEqual(cpu.user, 0.2, accuracy: 1e-9)
        XCTAssertEqual(cpu.idle, 0.8, accuracy: 1e-9)
    }

    func testZeroDeltaKeepsThePreviousMetricAndBaseline() throws {
        let collector = makeCollector()
        host.ticks = .success([core(user: 10, idle: 10)])
        let first = collector.sample()
        time.advance(seconds: 1)
        XCTAssertEqual(collector.sample(), first)

        host.ticks = .success([core(user: 40, idle: 20)])
        let measured = collector.sample()
        XCTAssertEqual(try XCTUnwrap(measured.value).total, 0.75, accuracy: 1e-9)

        time.advance(seconds: 1)
        XCTAssertEqual(collector.sample(), measured)
    }

    func testReadErrorIsUnavailableAndTheBaselineSurvives() throws {
        let collector = makeCollector()
        host.ticks = .success([core(user: 10, idle: 10)])
        _ = collector.sample()

        host.ticks = .failure(TelemetryError(reason: "no processor info"))
        XCTAssertEqual(collector.sample().unavailableReason, "no processor info")

        host.ticks = .success([core(user: 20, idle: 40)])
        XCTAssertEqual(try XCTUnwrap(collector.sample().value).total, 0.25, accuracy: 1e-9)
    }

    func testCoreCountChangeStartsANewBaseline() {
        let collector = makeCollector()
        host.ticks = .success([core(user: 10, idle: 10)])
        _ = collector.sample()
        host.ticks = .success([core(user: 20, idle: 20), core(user: 1, idle: 1)])

        XCTAssertTrue(collector.sample().isWarming)
    }

    func testDiscardBaselineMakesTheNextSampleWarming() throws {
        let collector = makeCollector()
        host.ticks = .success([core(user: 10, idle: 10)])
        _ = collector.sample()
        collector.discardBaseline()
        time.advance(seconds: 3600)
        host.ticks = .success([core(user: 1000, idle: 20)])

        XCTAssertTrue(collector.sample().isWarming)
        host.ticks = .success([core(user: 1010, idle: 50)])
        XCTAssertEqual(try XCTUnwrap(collector.sample().value).total, 0.25, accuracy: 1e-9)
    }

    func testCoreTypesNeedOneEntryPerCore() throws {
        let matching = makeCollector(coreTypes: [.efficiency, .performance])
        let mismatched = makeCollector(coreTypes: [.efficiency])
        host.ticks = .success([core(idle: 1), core(idle: 1)])
        _ = matching.sample()
        _ = mismatched.sample()
        host.ticks = .success([core(idle: 2), core(idle: 2)])

        XCTAssertEqual(try XCTUnwrap(matching.sample().value).coreTypes, [.efficiency, .performance])
        XCTAssertEqual(try XCTUnwrap(mismatched.sample().value).coreTypes, [])
    }

    func testLiveHostReportsEveryLogicalCore() throws {
        let live = LiveHostStatistics()

        let ticks = try live.coreTicks()

        XCTAssertEqual(Int64(ticks.count), LiveSysctl().integer("hw.logicalcpu"))
        XCTAssertGreaterThan(try live.pageSize(), 0)
        XCTAssertGreaterThan(try live.vmCounters().wired, 0)
    }
}
