import XCTest
@testable import MenuStatCore

private struct NoSMC: SMCTransport {
    func open(service: String) -> SMCOpenResult { .notFound }
}

/// Which seams a sample touched, in order.
private final class SeamLog {
    var seams: [String] = []
}

private struct LoggingHost: HostStatisticsProviding {
    let base: FakeHost
    let log: SeamLog

    func coreTicks() throws(TelemetryError) -> [CoreTicks] {
        log.seams.append("cpu")
        return try base.coreTicks()
    }

    func vmCounters() throws(TelemetryError) -> VMCounters {
        log.seams.append("memory")
        return try base.vmCounters()
    }

    func pageSize() throws(TelemetryError) -> UInt64 { try base.pageSize() }
}

private struct LoggingSysctl: SysctlReading {
    let base: FakeSysctl
    let log: SeamLog

    func integer(_ name: String) -> Int64? {
        if name == "kern.memorystatus_vm_pressure_level" { log.seams.append("pressure") }
        return base.integer(name)
    }

    func string(_ name: String) -> String? { base.string(name) }
    func swapUsage() -> SwapUsage? { base.swapUsage() }

    func bootDate() -> Date? {
        log.seams.append("uptime")
        return base.bootDate()
    }
}

private struct LoggingGPU: GPURegistryReading {
    let log: SeamLog

    func acceleratorProperties() throws(TelemetryError) -> [String: Any] {
        log.seams.append("gpu")
        return ["PerformanceStatistics": ["Device Utilization %": 10]]
    }
}

final class SystemSamplerTests: XCTestCase {
    private let time = FakeTimeSource()
    private let host = FakeHost()
    private let sysctl = FakeSysctl()
    private let processes = FakeProcesses()
    private let smc = FakeSMCTransport()
    private let fanConnection = FakeSMCConnection()
    private let log = SeamLog()

    override func setUp() {
        super.setUp()
        sysctl.integers = ["hw.logicalcpu": 2, "kern.memorystatus_vm_pressure_level": 1]
        sysctl.boot = time.wall - 100
        fanConnection.keys["F0Ac"] = .float(2500)
        smc.results["AppleSMCKeysEndpoint"] = [.opened(fanConnection)]
        processes.onRead = { [log] _ in log.seams.append("apps") }
        setLoad(busy: 0, idle: 0, cpuSeconds: 0)
    }

    private func makeSampler(smc: (any SMCTransport)? = nil) -> SystemSampler {
        SystemSampler(
            time: time, host: LoggingHost(base: host, log: log), sysctl: LoggingSysctl(base: sysctl, log: log),
            clusters: FakeClusters(), processes: processes, gpu: LoggingGPU(log: log), smc: smc ?? self.smc,
            totalMemory: 16 << 30
        )
    }

    private func setLoad(busy: UInt32, idle: UInt32, cpuSeconds: Double) {
        let core = CoreTicks(user: busy, system: 0, idle: idle, nice: 0)
        host.ticks = .success([core, core])
        processes.processes = [10: .running(cpuTicks: UInt64(cpuSeconds * 24_000_000), path: "/bin/tool")]
    }

    /// A sampler with a measured value for every subsystem.
    private func makeWarmSampler() -> (sampler: SystemSampler, snapshot: SystemSnapshot) {
        let sampler = makeSampler()
        sampler.prime()
        time.advance(seconds: 1)
        setLoad(busy: 25, idle: 75, cpuSeconds: 0.5)
        return (sampler, sampler.sample())
    }

    func testPrimeMakesTheFirstSampleComplete() throws {
        let snapshot = makeWarmSampler().snapshot

        let cpu = try XCTUnwrap(snapshot.cpu.value)
        XCTAssertEqual(cpu.total, 0.25, accuracy: 1e-9)
        XCTAssertEqual(cpu.perCore, [0.25, 0.25])
        XCTAssertEqual(try XCTUnwrap(snapshot.apps.value?.topCPU.first?.cpuPercent), 50, accuracy: 0.001)
        XCTAssertNotNil(snapshot.memory.value)
        XCTAssertNotNil(snapshot.gpu.value)
        XCTAssertNotNil(snapshot.fans.value)
        XCTAssertEqual(snapshot.pressure.value, .normal)
        XCTAssertEqual(snapshot.uptime.value?.sinceBoot, 101)
        XCTAssertEqual(snapshot.updatedAt, time.wall)
    }

    func testEachSubsystemReadsOnlyItsSeamAndSkippedMetricsKeepValueAndDate() {
        let cases: [(TelemetrySubsystems, String)] = [
            (.cpu, "cpu"), (.memory, "memory"), (.pressure, "pressure"), (.gpu, "gpu"),
            (.fans, "fans"), (.apps, "apps"), (.uptime, "uptime")
        ]
        for (subsystem, seam) in cases {
            smc.results["AppleSMCKeysEndpoint"] = [.opened(fanConnection)]
            let (sampler, before) = makeWarmSampler()
            time.advance(seconds: 60)
            setLoad(busy: 100, idle: 200, cpuSeconds: 2)
            log.seams = []
            let smcCalls = fanConnection.byteKeys.count

            let after = sampler.sample(subsystem)

            XCTAssertEqual(Set(log.seams), seam == "fans" ? [] : [seam], seam)
            XCTAssertEqual(fanConnection.byteKeys.count > smcCalls, seam == "fans", seam)
            XCTAssertEqual(after.updatedAt, time.wall, seam)
            assertSampled(after.cpu, before.cpu, seam == "cpu", seam)
            assertSampled(after.memory, before.memory, seam == "memory", seam)
            assertSampled(after.pressure, before.pressure, seam == "pressure", seam)
            assertSampled(after.gpu, before.gpu, seam == "gpu", seam)
            assertSampled(after.fans, before.fans, seam == "fans", seam)
            assertSampled(after.apps, before.apps, seam == "apps", seam)
            assertSampled(after.uptime, before.uptime, seam == "uptime", seam)
            if seam != "fans" {
                XCTAssertEqual(after.fanDiagnostics, before.fanDiagnostics, seam)
            }
        }
    }

    private func assertSampled<Value: Equatable>(
        _ after: Metric<Value>, _ before: Metric<Value>, _ sampled: Bool, _ message: String, line: UInt = #line
    ) {
        if sampled {
            XCTAssertEqual(after.updatedAt, time.wall, message, line: line)
        } else {
            XCTAssertEqual(after, before, message, line: line)
        }
    }

    func testUnrequestedSubsystemsStayNotSampled() {
        let snapshot = makeSampler().sample(.memory)

        XCTAssertNotNil(snapshot.memory.value)
        XCTAssertEqual(snapshot.cpu, .notSampled)
        XCTAssertEqual(snapshot.apps, .notSampled)
        XCTAssertEqual(snapshot.fans, .notSampled)
        XCTAssertEqual(snapshot.fanDiagnostics, .none)
    }

    func testSkippedCPULosesItsBaseline() {
        let sampler = makeSampler()
        sampler.prime(.cpu)
        _ = sampler.sample(.memory)
        time.advance(seconds: 3600)
        setLoad(busy: 25, idle: 75, cpuSeconds: 1)

        XCTAssertTrue(sampler.sample(.cpu).cpu.isWarming)
    }

    func testSkippedAppsLoseTheirBaseline() throws {
        let sampler = makeSampler()
        sampler.prime(.apps)
        _ = sampler.sample(.memory)
        time.advance(seconds: 3600)
        setLoad(busy: 25, idle: 75, cpuSeconds: 1)

        let apps = try XCTUnwrap(sampler.sample(.apps).apps.value)

        XCTAssertNil(apps.cpuWindow)
        XCTAssertTrue(apps.topCPU.isEmpty)
    }

    func testPrimeReadsOnlyTheRequestedDeltaSubsystems() throws {
        let sampler = makeSampler()
        sampler.prime(.apps)
        XCTAssertEqual(log.seams, ["apps"])
        time.advance(seconds: 1)
        setLoad(busy: 25, idle: 75, cpuSeconds: 1)

        let snapshot = sampler.sample()

        XCTAssertTrue(snapshot.cpu.isWarming)
        XCTAssertEqual(try XCTUnwrap(snapshot.apps.value).topCPU.count, 1)
    }

    func testPrimeReplacesAnOldBaselineEvenIfTheReadFails() {
        let sampler = makeSampler()
        sampler.prime(.cpu)
        time.advance(seconds: 3600)
        host.ticks = .failure(TelemetryError(reason: "no processor info"))
        sampler.prime(.cpu)
        setLoad(busy: 25, idle: 75, cpuSeconds: 1)

        XCTAssertTrue(sampler.sample(.cpu).cpu.isWarming)
    }

    func testReadsCPUFirstAndTheProcessScanLast() {
        _ = makeSampler(smc: NoSMC()).sample()

        XCTAssertEqual(log.seams.first, "cpu")
        XCTAssertEqual(log.seams.last, "apps")
    }
}
