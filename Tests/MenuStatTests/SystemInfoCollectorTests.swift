import XCTest
@testable import MenuStatCore

final class SystemInfoCollectorTests: XCTestCase {
    private let sysctl = FakeSysctl()
    private let clusters = FakeClusters()
    private let time = FakeTimeSource()

    override func setUp() {
        super.setUp()
        sysctl.integers = [
            "hw.logicalcpu": 4,
            "hw.nperflevels": 2,
            "hw.perflevel0.logicalcpu": 3,
            "hw.perflevel1.logicalcpu": 1
        ]
        sysctl.strings = [
            "machdep.cpu.brand_string": "Apple M1 Pro",
            "hw.perflevel0.name": "Performance",
            "hw.perflevel1.name": "Efficiency"
        ]
    }

    private func makeCollector() -> SystemInfoCollector {
        SystemInfoCollector(sysctl: sysctl, clusters: clusters, time: time)
    }

    func testDeviceTreeOrderFollowsLogicalID() {
        clusters.entries = [
            CoreCluster(logicalID: 3, clusterType: "E"),
            CoreCluster(logicalID: 0, clusterType: "E"),
            CoreCluster(logicalID: 2, clusterType: "X"),
            CoreCluster(logicalID: 1, clusterType: "P")
        ]

        let chip = makeCollector().chip

        XCTAssertEqual(chip.name, "Apple M1 Pro")
        XCTAssertEqual(chip.logicalCoreCount, 4)
        XCTAssertEqual(chip.coreTypes, [.efficiency, .performance, .unknown, .efficiency])
    }

    func testSysctlFallbackListsTheHighestPerfLevelFirst() {
        XCTAssertEqual(makeCollector().chip.coreTypes, [.efficiency, .performance, .performance, .performance])
    }

    func testPartialDeviceTreeFallsBackToSysctl() {
        clusters.entries = [CoreCluster(logicalID: 0, clusterType: "P")]
        sysctl.strings["hw.perflevel1.name"] = "Super"

        XCTAssertEqual(makeCollector().chip.coreTypes, [.unknown, .performance, .performance, .performance])
    }

    func testIncompletePerfLevelsGiveNoCoreTypes() {
        sysctl.integers["hw.perflevel1.logicalcpu"] = nil
        XCTAssertEqual(makeCollector().chip.coreTypes, [])

        sysctl.integers["hw.perflevel1.logicalcpu"] = 2
        XCTAssertEqual(makeCollector().chip.coreTypes, [])
    }

    func testUptimeSeparatesSleepFromAwakeTime() throws {
        time.uptime = 3600 * 1_000_000_000
        sysctl.boot = time.wall - 10000

        let uptime = try XCTUnwrap(makeCollector().sampleUptime().value)

        XCTAssertEqual(uptime.sinceBoot, 10000)
        XCTAssertEqual(uptime.awake, 3600)
    }

    func testBootDateAfterNowClampsToZero() throws {
        sysctl.boot = time.wall + 60

        XCTAssertEqual(try XCTUnwrap(makeCollector().sampleUptime().value).sinceBoot, 0)
    }

    func testMissingBootDateIsUnavailable() {
        XCTAssertNotNil(makeCollector().sampleUptime().unavailableReason)
    }

    /// Virtual machines can lack cluster types, so an empty list is valid.
    func testLiveClustersCoverEveryCoreOrNone() {
        let entries = LiveCoreClusters().clusters()

        if !entries.isEmpty {
            XCTAssertEqual(Set(entries.map(\.logicalID)).count, ProcessInfo.processInfo.processorCount)
            XCTAssertTrue(entries.allSatisfy { !$0.clusterType.isEmpty && !$0.clusterType.contains("\0") })
        }
    }
}
