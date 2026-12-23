import Darwin
import XCTest
@testable import MenuStatCLIKit
@testable import MenuStatCore

final class CLIRunnerTests: XCTestCase {
    func testRunFansOnlyReadsSMC() throws {
        let dependencies = CLITestDependencies()
        let sampler = SystemSampler(
            time: dependencies, host: dependencies, sysctl: dependencies, clusters: dependencies,
            processes: dependencies, gpu: dependencies, smc: dependencies, totalMemory: 16_000_000_000
        )
        var output: [String] = []
        let runner = CLIRunner(sampler: sampler) { output.append($0) }

        try runner.runFans(json: true)

        XCTAssertEqual(dependencies.openedServices, ["AppleSMCKeysEndpoint", "AppleSMC"])
        let json = try XCTUnwrap(output.first)
        let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        XCTAssertEqual(payload["schema_version"] as? Int, 2)
        XCTAssertEqual(payload["state"] as? String, "unavailable")
    }

    func testRunTopOnlySamplesApps() throws {
        let dependencies = CLITestDependencies()
        let time = FakeTimeSource()
        let processes = FakeProcesses()
        processes.processes[42] = .running(footprint: 4096, name: "Example")
        var reads: [pid_t] = []
        processes.onRead = { pid in
            reads.append(pid)
            time.advance(seconds: 0.25)
        }
        let sampler = SystemSampler(
            time: time, host: dependencies, sysctl: dependencies, clusters: dependencies,
            processes: processes, gpu: dependencies, smc: UnexpectedSMC(), totalMemory: 16_000_000_000
        )
        var output: [String] = []
        let runner = CLIRunner(sampler: sampler) { output.append($0) }

        try runner.runTop(sort: .cpu, limit: 1, json: true)

        XCTAssertEqual(reads, [42, 42])
        let json = try XCTUnwrap(output.first)
        let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        XCTAssertEqual(payload["state"] as? String, "available")
        XCTAssertEqual(payload["cpu_window_seconds"] as? Double, 0.25)
        let apps = try XCTUnwrap(payload["apps"] as? [[String: Any]])
        XCTAssertEqual(apps.first?["name"] as? String, "Example")
    }

    func testDashboardValidatesFiniteBoundedIntervals() throws {
        for input in ["inf", "-inf", "nan", "1e30", "0", "-1", "0.1", "3601"] {
            XCTAssertThrowsError(try Dashboard.parse(["--interval=\(input)"]), input)
        }
        for input in ["0.2", "3600"] {
            let dashboard = try Dashboard.parse(["--interval", input])
            XCTAssertNoThrow(try dashboard.validate())
            XCTAssertEqual(dashboard.interval, Double(input))
        }
    }

    func testCleanSecondsHandlesNonfiniteAndHugeValues() {
        XCTAssertEqual(Double.infinity.cleanSeconds, "inf")
        XCTAssertEqual(Double.nan.cleanSeconds, "nan")
        XCTAssertEqual(Double(1e30).cleanSeconds, "1e+30")
        XCTAssertEqual(Double(3600).cleanSeconds, "3600")
    }

    func testTopValidatesLimitAndAcceptsOnlyCurrentSorts() throws {
        for input in ["0", "31"] {
            XCTAssertThrowsError(try Top.parse(["--limit", input]), input)
        }
        for input in ["1", "30"] {
            let top = try Top.parse(["--limit", input])
            XCTAssertNoThrow(try top.validate())
            XCTAssertEqual(top.limit, Int(input))
        }
        XCTAssertThrowsError(try Top.parse(["--by", "heat"]))
        XCTAssertEqual(try Top.parse(["--by", "impact"]).by, .impact)
    }
}

private final class CLITestDependencies: HostStatisticsProviding, SysctlReading, CoreClusterReading, ProcessInspecting,
    GPURegistryReading, SMCTransport, TimeSource
{
    var openedServices: [String] = []
    let timebase = MachTimebase(numer: 1, denom: 1)

    func uptimeNanoseconds() -> UInt64 { 0 }
    func wallDate() -> Date { TestSnapshots.updatedAt }

    func clusters() -> [CoreCluster] {
        [CoreCluster(logicalID: 0, clusterType: "E")]
    }

    func integer(_ name: String) -> Int64? {
        XCTAssertEqual(name, "hw.logicalcpu")
        return 1
    }

    func string(_ name: String) -> String? {
        XCTAssertEqual(name, "machdep.cpu.brand_string")
        return "Apple Test"
    }

    func open(service: String) -> SMCOpenResult {
        openedServices.append(service)
        return .notFound
    }

    func coreTicks() throws(TelemetryError) -> [CoreTicks] {
        XCTFail("Unexpected CPU tick read")
        return []
    }

    func vmCounters() throws(TelemetryError) -> VMCounters {
        XCTFail("Unexpected memory counter read")
        return VMCounters()
    }

    func pageSize() throws(TelemetryError) -> UInt64 {
        XCTFail("Unexpected page size read")
        return 16384
    }

    func swapUsage() -> SwapUsage? {
        XCTFail("Unexpected swap usage read")
        return nil
    }

    func bootDate() -> Date? {
        XCTFail("Unexpected boot time read")
        return nil
    }

    func processIDs() throws(TelemetryError) -> [pid_t] {
        XCTFail("Fans must not list processes")
        return []
    }

    func read(_ pid: pid_t) -> ProcessReadResult {
        XCTFail("Fans must not read process counters")
        return .denied
    }

    func executablePath(_ pid: pid_t) -> String? {
        XCTFail("Fans must not read executable paths")
        return nil
    }

    func processName(_ pid: pid_t) -> String? {
        XCTFail("Fans must not read process names")
        return nil
    }

    func acceleratorProperties() throws(TelemetryError) -> [String: Any] {
        XCTFail("Unexpected GPU property read")
        return [:]
    }

    func invalidateAccelerator() {
        XCTFail("Unexpected GPU access")
    }
}

private struct UnexpectedSMC: SMCTransport {
    func open(service: String) -> SMCOpenResult {
        XCTFail("Top must not open SMC service \(service)")
        return .notFound
    }
}
