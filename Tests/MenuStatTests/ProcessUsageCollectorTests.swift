import Darwin
import XCTest
@testable import MenuStatCore

final class ProcessUsageCollectorTests: XCTestCase {
    private let processes = FakeProcesses()
    private let time = FakeTimeSource()

    private func makeCollector(totalMemory: UInt64 = 1000) -> ProcessUsageCollector {
        ProcessUsageCollector(inspector: processes, time: time, totalMemory: totalMemory)
    }

    /// The fake timebase is 125/3, so one second is 24 million ticks.
    private func ticks(_ seconds: Double) -> UInt64 { UInt64(seconds * 24_000_000) }

    /// A `startTicks` value for a process that starts now.
    private var startingNow: UInt64 { ticks(Double(time.uptime) / 1_000_000_000) }

    private func uuid(_ last: UInt8) -> UUID {
        UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, last))
    }

    private func value(of collector: ProcessUsageCollector) throws -> AppUsageSnapshot {
        try XCTUnwrap(collector.sample().value)
    }

    func testMachTicksConvertToNanoseconds() throws {
        let collector = makeCollector()
        processes.processes = [10: .running(path: "/bin/busy")]
        _ = collector.sample()
        time.advance(seconds: 1)
        processes.processes = [10: .running(cpuTicks: ticks(1), path: "/bin/busy")]

        let apps = try value(of: collector)

        // Ticks read as nanoseconds give 2.4.
        XCTAssertEqual(try XCTUnwrap(apps.topCPU.first?.cpuPercent), 100, accuracy: 0.001)
        XCTAssertEqual(apps.cpuWindow, 1)
    }

    func testFirstScanRanksMemoryOnly() throws {
        processes.processes = [10: .running(cpuTicks: ticks(5), footprint: 100, path: "/bin/tool")]

        let apps = try value(of: makeCollector())

        XCTAssertEqual(apps.topMemory.map(\.name), ["tool"])
        XCTAssertNil(apps.topMemory.first?.cpuPercent)
        XCTAssertNil(apps.topMemory.first?.impactScore)
        XCTAssertEqual(apps.topCPU, [])
        XCTAssertEqual(apps.topImpact, [])
        XCTAssertNil(apps.cpuWindow)
    }

    func testExecDropsTheCachedIdentityAndKeepsTheBaseline() throws {
        let collector = makeCollector()
        processes.processes = [10: .running(uuid: uuid(1), path: "/bin/sh")]
        _ = collector.sample()
        time.advance(seconds: 1)
        _ = collector.sample()
        XCTAssertEqual(processes.pathLookups, [10])

        time.advance(seconds: 1)
        processes.processes = [10: .running(cpuTicks: ticks(0.5), uuid: uuid(2), path: "/usr/bin/perl")]
        let apps = try value(of: collector)

        XCTAssertEqual(apps.topCPU.map(\.name), ["perl"])
        XCTAssertEqual(try XCTUnwrap(apps.topCPU.first?.cpuPercent), 50, accuracy: 0.001)
        XCTAssertEqual(processes.pathLookups, [10, 10])
    }

    func testReusedPIDGetsANewIdentityAndBaseline() throws {
        let collector = makeCollector()
        processes.processes = [10: .running(cpuTicks: ticks(100), path: "/bin/old")]
        _ = collector.sample()

        time.advance(seconds: 0.5)
        let start = startingNow
        time.advance(seconds: 0.5)
        processes.processes = [10: .running(cpuTicks: ticks(0.25), startTicks: start, path: "/bin/new")]
        let apps = try value(of: collector)

        XCTAssertEqual(apps.topCPU.map(\.name), ["new"])
        XCTAssertEqual(try XCTUnwrap(apps.topCPU.first?.cpuPercent), 25, accuracy: 0.001)
    }

    func testCounterDecreaseIsUnmeasuredThenResets() throws {
        let collector = makeCollector()
        processes.processes = [10: .running(cpuTicks: ticks(5), path: "/bin/tool")]
        _ = collector.sample()

        time.advance(seconds: 1)
        processes.processes = [10: .running(cpuTicks: ticks(1), path: "/bin/tool")]
        XCTAssertEqual(try value(of: collector).topCPU, [])

        time.advance(seconds: 1)
        processes.processes = [10: .running(cpuTicks: ticks(1.5), path: "/bin/tool")]
        XCTAssertEqual(try XCTUnwrap(value(of: collector).topCPU.first?.cpuPercent), 50, accuracy: 0.001)
    }

    func testProcessBornBetweenScansIsChargedToTheWindow() throws {
        let collector = makeCollector()
        processes.processes = [:]
        _ = collector.sample()

        time.advance(seconds: 1.5)
        let start = startingNow
        time.advance(seconds: 0.5)
        processes.processes = [20: .running(cpuTicks: ticks(0.4), startTicks: start, path: "/usr/bin/clang")]

        // 0.4 CPU seconds in a 2 second window.
        XCTAssertEqual(try XCTUnwrap(value(of: collector).topCPU.first?.cpuPercent), 20, accuracy: 0.001)
    }

    func testOlderProcessWithoutABaselineIsUnmeasuredNotZero() throws {
        let collector = makeCollector()
        processes.processes = [10: .running(footprint: 10, path: "/bin/tool")]
        _ = collector.sample()

        time.advance(seconds: 1)
        processes.processes = [
            10: .running(cpuTicks: ticks(0.1), footprint: 10, path: "/bin/tool"),
            11: .running(cpuTicks: ticks(9), footprint: 20, path: "/bin/tool"),
            12: .running(cpuTicks: ticks(9), footprint: 500, path: "/bin/hidden")
        ]
        let apps = try value(of: collector)

        let tool = try XCTUnwrap(apps.topCPU.first)
        XCTAssertEqual(apps.topCPU.count, 1)
        XCTAssertEqual(try XCTUnwrap(tool.cpuPercent), 10, accuracy: 0.001)
        XCTAssertEqual(tool.processCount, 2)
        XCTAssertEqual(tool.memoryBytes, 30)
        XCTAssertEqual(apps.topMemory.map(\.name), ["hidden", "tool"])
        XCTAssertNil(apps.topMemory.first?.cpuPercent)
    }

    func testEachProcessUsesItsOwnReadTime() throws {
        let collector = makeCollector()
        processes.processes = [1: .running(path: "/bin/a"), 2: .running(path: "/bin/b")]
        processes.onRead = { [time] pid in
            if pid == 1 { time.advance(seconds: 1) }
        }
        _ = collector.sample()

        processes.onRead = nil
        time.advance(seconds: 2)
        processes.processes = [1: .running(cpuTicks: ticks(3), path: "/bin/a"), 2: .running(cpuTicks: ticks(2), path: "/bin/b")]
        let apps = try value(of: collector)

        XCTAssertEqual(apps.topCPU.compactMap(\.cpuPercent), [100, 100])
    }

    func testZeroElapsedScanIsUnmeasuredAndKeepsTheBaseline() throws {
        let collector = makeCollector()
        processes.processes = [10: .running(footprint: 1, path: "/bin/tool")]
        _ = collector.sample()

        // The scan starts at the baseline time, but the read is later than it.
        processes.processes = [10: .running(cpuTicks: ticks(0.5), footprint: 2, path: "/bin/tool")]
        processes.onRead = { [time] _ in time.advance(seconds: 1) }
        let stalled = try value(of: collector)

        XCTAssertNil(stalled.cpuWindow)
        XCTAssertEqual(stalled.topCPU, [])
        XCTAssertEqual(stalled.topImpact, [])
        XCTAssertEqual(stalled.topMemory.map(\.memoryBytes), [2])
        XCTAssertEqual(stalled.visibility.accessibleProcessCount, 1)

        processes.onRead = nil
        time.advance(seconds: 1)
        processes.processes = [10: .running(cpuTicks: ticks(1), path: "/bin/tool")]
        let apps = try value(of: collector)

        // 1 CPU second in the 2 seconds since the first scan.
        XCTAssertEqual(apps.cpuWindow, 2)
        XCTAssertEqual(try XCTUnwrap(apps.topCPU.first?.cpuPercent), 50, accuracy: 0.001)
    }

    func testEarlierUptimeIsUnmeasuredAndKeepsTheBaseline() throws {
        let collector = makeCollector()
        processes.processes = [10: .running(path: "/bin/tool")]
        _ = collector.sample()
        let baselineUptime = time.uptime

        time.uptime = baselineUptime - 1_000_000_000
        processes.processes = [10: .running(cpuTicks: ticks(0.5), path: "/bin/tool")]
        let stalled = try value(of: collector)

        XCTAssertNil(stalled.cpuWindow)
        XCTAssertEqual(stalled.topCPU, [])
        XCTAssertEqual(stalled.topImpact, [])
        XCTAssertEqual(stalled.topMemory.map(\.name), ["tool"])

        time.uptime = baselineUptime + 2_000_000_000
        processes.processes = [10: .running(cpuTicks: ticks(1), path: "/bin/tool")]
        let apps = try value(of: collector)

        XCTAssertEqual(apps.cpuWindow, 2)
        XCTAssertEqual(try XCTUnwrap(apps.topCPU.first?.cpuPercent), 50, accuracy: 0.001)
    }

    func testImpactScoreAddsWeightedMemoryShare() throws {
        let collector = makeCollector(totalMemory: 1000)
        processes.processes = [10: .running(footprint: 250, path: "/bin/tool")]
        _ = collector.sample()
        time.advance(seconds: 1)
        processes.processes = [10: .running(cpuTicks: ticks(0.5), footprint: 250, path: "/bin/tool")]

        let apps = try value(of: collector)

        XCTAssertEqual(try XCTUnwrap(apps.topImpact.first?.impactScore), 50 + 0.35 * 25, accuracy: 0.001)
    }

    func testDeniedCountsAsInaccessibleAndExitedDoesNotCount() throws {
        processes.processes = [
            1: FakeProcess(result: .denied),
            2: .running(path: "/bin/a"),
            3: FakeProcess(result: .exited),
            4: .running(path: "/bin/b")
        ]

        let visibility = try value(of: makeCollector()).visibility

        XCTAssertEqual(visibility.accessibleProcessCount, 2)
        XCTAssertEqual(visibility.inaccessibleProcessCount, 1)
        XCTAssertEqual(visibility.totalProcessCount, 3)
        XCTAssertEqual(visibility.scope, .currentUser)
    }

    func testRankingsAreCompleteAndTiesSortByNameThenID() throws {
        let collector = makeCollector()
        var table: [pid_t: FakeProcess] = [:]
        for pid in pid_t(1)...35 {
            table[pid] = .running(footprint: 1, path: "/bin/tool-\(String(format: "%02d", 36 - pid))")
        }
        table[36] = .running(footprint: 1, path: "/opt/bin/tool-01")
        processes.processes = table
        _ = collector.sample()
        time.advance(seconds: 1)

        let apps = try value(of: collector)

        XCTAssertEqual(apps.topMemory.count, 36)
        XCTAssertEqual(apps.topCPU.count, 36)
        XCTAssertEqual(apps.topImpact.count, 36)
        XCTAssertEqual(apps.topCPU.prefix(3).map(\.id), ["exec:/bin/tool-01", "exec:/opt/bin/tool-01", "exec:/bin/tool-02"])
    }

    func testFallsBackToTheProcessName() throws {
        processes.processes = [7: .running(name: "daemon"), 8: .running()]

        let apps = try value(of: makeCollector())

        XCTAssertEqual(apps.topMemory.map(\.id), ["name:daemon", "pid:8"])
    }

    func testListFailureIsUnavailableAndTheBaselineSurvives() throws {
        let collector = makeCollector()
        processes.processes = [10: .running(path: "/bin/tool")]
        _ = collector.sample()

        processes.listError = TelemetryError(reason: "no process list")
        XCTAssertEqual(collector.sample().unavailableReason, "no process list")

        processes.listError = nil
        time.advance(seconds: 2)
        processes.processes = [10: .running(cpuTicks: ticks(1), path: "/bin/tool")]
        XCTAssertEqual(try XCTUnwrap(value(of: collector).topCPU.first?.cpuPercent), 50, accuracy: 0.001)
    }

    func testPrimeRecordsABaselineWithoutPublishing() throws {
        let collector = makeCollector()
        processes.processes = [10: .running(path: "/bin/tool")]

        collector.prime()
        XCTAssertEqual(collector.latest, .notSampled)

        time.advance(seconds: 1)
        processes.processes = [10: .running(cpuTicks: ticks(1), path: "/bin/tool")]
        XCTAssertEqual(try value(of: collector).topCPU.count, 1)
    }

    func testDiscardBaselineKeepsTheLatestResult() throws {
        let collector = makeCollector()
        processes.processes = [10: .running(path: "/bin/tool")]
        let first = collector.sample()

        collector.discardBaseline()
        XCTAssertEqual(collector.latest, first)

        time.advance(seconds: 1)
        let apps = try value(of: collector)
        XCTAssertEqual(apps.topCPU, [])
        XCTAssertNil(apps.cpuWindow)
    }

    func testFullPIDBufferIsReadAgainWithDoubleCapacity() throws {
        var capacities: [Int] = []

        let pids = try LiveProcessInspector.processIDs { buffer, byteCount in
            guard let buffer else { return 100 }
            let capacity = Int(byteCount) / MemoryLayout<pid_t>.stride
            capacities.append(capacity)
            let typed = buffer.bindMemory(to: pid_t.self, capacity: capacity)
            let count = capacities.count == 1 ? capacity : capacity - 1
            for index in 0..<count { typed[index] = pid_t(index) }
            return Int32(count)
        }

        XCTAssertEqual(capacities, [164, 328])
        // PIDs 0...326. The one unused slot is not a second PID 0.
        XCTAssertEqual(pids.count, 327)
        XCTAssertEqual(pids.first, 0)
        XCTAssertEqual(pids.last, 326)
    }

    func testPIDListKeepsKernelTaskAndDropsUnusedSlots() throws {
        let pids = try LiveProcessInspector.processIDs { buffer, byteCount in
            guard let buffer else { return 3 }
            let typed = buffer.bindMemory(to: pid_t.self, capacity: Int(byteCount) / MemoryLayout<pid_t>.stride)
            typed[0] = 7
            typed[1] = 0
            return 2
        }

        XCTAssertEqual(pids, [7, 0])
    }

    func testPIDBufferIsRetriedOnlyOnce() throws {
        var fills = 0

        let pids = try LiveProcessInspector.processIDs { buffer, byteCount in
            guard let buffer else { return 1000 }
            fills += 1
            let capacity = Int(byteCount) / MemoryLayout<pid_t>.stride
            buffer.bindMemory(to: pid_t.self, capacity: capacity).update(repeating: 1, count: capacity)
            return Int32(capacity)
        }

        XCTAssertEqual(fills, 2)
        XCTAssertEqual(pids.count, 2500)
    }

    func testEmptyPIDListIsAnError() {
        XCTAssertThrowsError(try LiveProcessInspector.processIDs { _, _ in 0 })
    }

    func testMapsReadErrors() {
        XCTAssertEqual(LiveProcessInspector.failure(errorCode: EPERM), .denied)
        XCTAssertEqual(LiveProcessInspector.failure(errorCode: EACCES), .denied)
        XCTAssertEqual(LiveProcessInspector.failure(errorCode: ESRCH), .exited)
    }

    func testLiveInspectorReadsThisProcess() throws {
        let live = LiveProcessInspector()
        let pid = getpid()

        let pids = try live.processIDs()
        XCTAssertTrue(pids.contains(pid))
        XCTAssertEqual(pids.filter { $0 == 0 }.count, 1)
        XCTAssertNotNil(live.executablePath(pid))
        XCTAssertNotNil(live.processName(pid))
        guard case let .counters(counters) = live.read(pid) else { return XCTFail("Own process was not readable") }
        XCTAssertGreaterThan(counters.footprintBytes, 0)
        XCTAssertEqual(live.read(pid_t.max), .exited)
    }

    /// Ground truth for the tick unit: a spinning thread uses about one core. Unscaled ticks give about 0.02.
    func testLiveCPUTimeConvertsToWallTime() {
        let live = LiveProcessInspector()
        let time = LiveTimeSource()
        guard case let .counters(before) = live.read(getpid()) else { return XCTFail("Own process was not readable") }
        let start = time.uptimeNanoseconds()
        while time.uptimeNanoseconds() - start < 200_000_000 {}
        guard case let .counters(after) = live.read(getpid()) else { return XCTFail("Own process was not readable") }
        let elapsed = time.uptimeNanoseconds() - start

        let cores = Double(time.timebase.nanoseconds(fromTicks: after.cpuTicks - before.cpuTicks)) / Double(elapsed)

        XCTAssertGreaterThan(cores, 0.25)
        XCTAssertLessThan(cores, Double(ProcessInfo.processInfo.processorCount) + 0.5)
    }
}
