import XCTest
@testable import MenuStatCore

final class MemoryCollectorTests: XCTestCase {
    private let host = FakeHost()
    private let sysctl = FakeSysctl()
    private let time = FakeTimeSource()
    private let page: UInt64 = 16384
    private let total: UInt64 = 16 << 30

    private func makeCollector() -> MemoryCollector {
        MemoryCollector(host: host, sysctl: sysctl, time: time, totalMemory: total)
    }

    private func setPressure(_ level: Int64) {
        sysctl.integers["kern.memorystatus_vm_pressure_level"] = level
    }

    func testMatchesActivityMonitorAndCountsSpeculativePagesOnce() throws {
        host.counters = .success(VMCounters(
            free: 100, speculative: 40, active: 600, inactive: 250, wired: 300,
            compressor: 80, purgeable: 50, internal: 500, external: 200
        ))

        let memory = try XCTUnwrap(makeCollector().sample().value)

        XCTAssertEqual(memory.appMemory, 450 * page)
        XCTAssertEqual(memory.wired, 300 * page)
        XCTAssertEqual(memory.compressed, 80 * page)
        XCTAssertEqual(memory.used, (450 + 300 + 80) * page)
        XCTAssertEqual(memory.free, 60 * page)
        XCTAssertEqual(memory.cachedFiles, 250 * page)
        XCTAssertEqual(memory.available, (60 + 250) * page)
        XCTAssertEqual(memory.active, 600 * page)
        XCTAssertEqual(memory.inactive, 250 * page)
        XCTAssertEqual(memory.speculative, 40 * page)
        XCTAssertEqual(memory.purgeable, 50 * page)
        XCTAssertEqual(memory.pageSize, page)
        XCTAssertEqual(memory.total, total)
    }

    func testSubtractionsSaturateAtZero() throws {
        host.counters = .success(VMCounters(free: 1, speculative: 2, purgeable: 9, internal: 3))

        let memory = try XCTUnwrap(makeCollector().sample().value)

        XCTAssertEqual(memory.appMemory, 0)
        XCTAssertEqual(memory.free, 0)
    }

    func testMissingSwapDoesNotFailTheSnapshot() throws {
        XCTAssertNil(try XCTUnwrap(makeCollector().sample().value).swap)

        sysctl.swap = SwapUsage(used: 1, total: 2)

        XCTAssertEqual(try XCTUnwrap(makeCollector().sample().value).swap, SwapUsage(used: 1, total: 2))
    }

    func testHostErrorsAreUnavailable() {
        host.counters = .failure(TelemetryError(reason: "no vm statistics"))
        XCTAssertEqual(makeCollector().sample().unavailableReason, "no vm statistics")

        host.counters = .success(VMCounters())
        host.bytesPerPage = .failure(TelemetryError(reason: "no page size"))
        XCTAssertEqual(makeCollector().sample().unavailableReason, "no page size")
    }

    func testMapsKernelPressureLevels() {
        for (level, expected) in [(1, MemoryPressure.normal), (2, .warning), (4, .critical)] {
            setPressure(Int64(level))

            XCTAssertEqual(makeCollector().samplePressure(), Metric(.available(expected), updatedAt: time.wall))
        }
    }

    func testUnknownPressureLevelIsUnavailable() {
        setPressure(3)

        XCTAssertEqual(makeCollector().samplePressure().unavailableReason, "Unrecognized kernel pressure level 3")
    }

    func testMissingPressureLevelIsUnavailable() {
        XCTAssertEqual(makeCollector().samplePressure().unavailableReason, "Unable to read kernel memory pressure")
    }

    func testLiveSysctlReadsEachValueShape() throws {
        let live = LiveSysctl()

        XCTAssertEqual(live.integer("hw.memsize"), Int64(ProcessInfo.processInfo.physicalMemory))
        XCTAssertEqual(live.integer("hw.logicalcpu"), Int64(ProcessInfo.processInfo.processorCount))
        XCTAssertNotNil(try MemoryPressure(rawValue: Int(XCTUnwrap(live.integer("kern.memorystatus_vm_pressure_level")))))
        XCTAssertFalse(try XCTUnwrap(live.string("machdep.cpu.brand_string")).contains("\0"))
        XCTAssertNotNil(live.swapUsage())
        XCTAssertLessThan(try XCTUnwrap(live.bootDate()), Date())
        XCTAssertNil(live.integer("menustat.missing"))
        XCTAssertNil(live.string("menustat.missing"))
    }
}
