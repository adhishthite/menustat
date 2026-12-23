import ArgumentParser
import XCTest
@testable import MenuStatCLIKit
@testable import MenuStatCore

final class CLIRendererTests: XCTestCase {
    func testDashboardContainsPrimarySections() {
        let output = CLIRenderer.dashboard(snapshot: TestSnapshots.system(), interval: 2, width: 80)

        for label in ["MenuStat", "refresh 2s", "CPU", "Memory", "GPU", "Pressure", "Fans", "Top by CPU + memory"] {
            XCTAssertTrue(output.contains(label), label)
        }
    }

    func testPlainSnapshotShowsUnavailableAndWarmingTelemetry() {
        let snapshot = TestSnapshots.system(
            cpu: .notSampled,
            gpu: Metric(.unavailable(reason: "no gpu"), updatedAt: TestSnapshots.updatedAt),
            fans: Metric(.unavailable(reason: "no fans"), updatedAt: TestSnapshots.updatedAt)
        )
        let output = CLIRenderer.plainSnapshot(snapshot: snapshot)

        XCTAssertFalse(output.contains("\u{1B}"))
        XCTAssertTrue(output.contains("CPU: Warming up"))
        XCTAssertTrue(output.contains("GPU: --"))
        XCTAssertTrue(output.contains("Fans: -- (no fans)"))
    }

    func testTopUsesRequestedRankingsAndRendersVisibility() throws {
        let command = try MenuStatCommand.parseAsRoot(["top", "--by", "impact", "--limit", "30", "--json"])
        let top = try XCTUnwrap(command as? Top)
        let apps = TestSnapshots.appUsage(count: 40)
        let snapshot = TestSnapshots.system(apps: TestSnapshots.available(apps))

        XCTAssertEqual(CLIRenderer.topApps(snapshot: snapshot, sort: .cpu, limit: 1), Array(apps.topCPU.prefix(1)))
        XCTAssertEqual(CLIRenderer.topApps(snapshot: snapshot, sort: .memory, limit: 1), Array(apps.topMemory.prefix(1)))

        let text = CLIRenderer.top(snapshot: snapshot, sort: top.by, limit: top.limit)
        XCTAssertTrue(text.contains("30."))
        XCTAssertFalse(text.contains("31."))
        XCTAssertTrue(text.contains("Current user only: 80 of 83 processes"))

        let object = try jsonObject(CLIJSON.top(snapshot, sort: top.by, limit: top.limit))
        let rows = try XCTUnwrap(object["apps"] as? [[String: Any]])
        XCTAssertEqual(rows.count, 30)
        XCTAssertEqual(rows.first?["impact_score"] as? Double, apps.topImpact.first?.impactScore)
        XCTAssertEqual(rows.first?["path"] as? String, "/Applications/Example 0.app")
        XCTAssertEqual(rows.first?["process_count"] as? Int, 2)
        XCTAssertEqual(object["schema_version"] as? Int, 2)
        XCTAssertEqual(object["sort"] as? String, "impact")
        XCTAssertEqual(object["cpu_window_seconds"] as? Double, 0.25)
        XCTAssertNil(rows.first?["heat_score"])
        let visibility = try XCTUnwrap(object["visibility"] as? [String: Any])
        XCTAssertEqual(visibility["accessible_process_count"] as? Int, 80)
        XCTAssertEqual(visibility["inaccessible_process_count"] as? Int, 3)
        XCTAssertEqual(visibility["total_process_count"] as? Int, 83)
        XCTAssertEqual(visibility["scope"] as? String, "currentUser")
    }

    func testSnapshotJSONUsesSnakeCaseMetricStatesAndPercentValues() throws {
        let object = try jsonObject(CLIJSON.snapshot(TestSnapshots.system()))
        let cpu = try XCTUnwrap(object["cpu"] as? [String: Any])
        let memory = try XCTUnwrap(object["memory"] as? [String: Any])
        let uptime = try XCTUnwrap(object["uptime"] as? [String: Any])

        let fans = try XCTUnwrap(object["fans"] as? [String: Any])
        XCTAssertNil(fans["schema_version"])
        XCTAssertEqual(object["schema_version"] as? Int, 2)
        XCTAssertEqual(object["updated_at"] as? String, "2023-11-14T22:13:20Z")
        XCTAssertEqual(cpu["state"] as? String, "available")
        XCTAssertEqual(cpu["chip_name"] as? String, "Apple Test")
        XCTAssertEqual(cpu["core_types"] as? [String], TestSnapshots.cpu.coreTypes.map(\.rawValue))
        XCTAssertEqual(cpu["updated_at"] as? String, "2023-11-14T22:13:20Z")
        XCTAssertEqual(cpu["total_percent"] as? Double, 42)
        XCTAssertEqual(memory["app_memory_bytes"] as? Int, 6_600_000_000)
        XCTAssertEqual(memory["cached_files_bytes"] as? Int, 5_400_000_000)
        XCTAssertEqual(memory["swap_used_bytes"] as? Int, 50_000_000)
        XCTAssertEqual(memory["swap_total_bytes"] as? Int, 100_000_000)
        XCTAssertEqual(uptime["since_boot_seconds"] as? Int, 3661)
        XCTAssertEqual(uptime["awake_seconds"] as? Int, 3600)
    }

    func testSnapshotJSONCapsAppRankingsIndependentlyOfTopLimit() throws {
        let apps = TestSnapshots.appUsage(count: 40)
        let snapshot = TestSnapshots.system(apps: TestSnapshots.available(apps))
        let object = try jsonObject(CLIJSON.snapshot(snapshot))
        let rankings = try XCTUnwrap(object["apps"] as? [String: Any])
        XCTAssertNil(rankings["top_heat"])
        for (key, expected) in [("top_cpu", apps.topCPU), ("top_memory", apps.topMemory), ("top_impact", apps.topImpact)] {
            let rows = try XCTUnwrap(rankings[key] as? [[String: Any]])
            XCTAssertEqual(rows.compactMap { $0["name"] as? String }, expected.prefix(12).map(\.name), key)
            XCTAssertEqual(rows.count, 12, key)
        }

        let command = try MenuStatCommand.parseAsRoot(["top", "--limit", "30", "--json"])
        let top = try XCTUnwrap(command as? Top)
        let topJSON = try jsonObject(CLIJSON.top(snapshot, sort: top.by, limit: top.limit))
        XCTAssertEqual((topJSON["apps"] as? [[String: Any]])?.count, 30)
    }

    func testTopJSONReportsWarmingWhenCPUWindowIsUnmeasured() throws {
        let apps = TestSnapshots.appUsage(count: 2, cpuWindow: nil)
        let snapshot = TestSnapshots.system(apps: TestSnapshots.available(apps))

        for sort in [TopSort.cpu, .impact] {
            let object = try jsonObject(CLIJSON.top(snapshot, sort: sort, limit: 10))
            XCTAssertEqual(object["state"] as? String, "warming")
            XCTAssertEqual(object["updated_at"] as? String, "2023-11-14T22:13:20Z")
            XCTAssertTrue(object["apps"] is NSNull)
            XCTAssertTrue(object["cpu_window_seconds"] is NSNull)
        }

        let memory = try jsonObject(CLIJSON.top(snapshot, sort: .memory, limit: 10))
        XCTAssertEqual(memory["state"] as? String, "available")
        XCTAssertTrue(memory["cpu_window_seconds"] is NSNull)
        XCTAssertEqual((memory["apps"] as? [[String: Any]])?.count, 2)
    }

    func testSnapshotJSONEncodesNullForUnavailableAndWarmingMeasurements() throws {
        let snapshot = TestSnapshots.system(
            cpu: Metric(.warming, updatedAt: TestSnapshots.updatedAt),
            memory: .notSampled,
            gpu: Metric(.unavailable(reason: "no gpu"), updatedAt: TestSnapshots.updatedAt),
            apps: TestSnapshots.available(TestSnapshots.appUsage(count: 2, cpuWindow: nil))
        )
        let object = try jsonObject(CLIJSON.snapshot(snapshot))
        let cpu = try XCTUnwrap(object["cpu"] as? [String: Any])
        let memory = try XCTUnwrap(object["memory"] as? [String: Any])
        let gpu = try XCTUnwrap(object["gpu"] as? [String: Any])
        let apps = try XCTUnwrap(object["apps"] as? [String: Any])
        let memoryRows = try XCTUnwrap(apps["top_memory"] as? [[String: Any]])

        XCTAssertEqual(cpu["state"] as? String, "warming")
        XCTAssertEqual(cpu["chip_name"] as? String, "Apple Test")
        XCTAssertEqual(cpu["core_types"] as? [String], TestSnapshots.cpu.coreTypes.map(\.rawValue))
        XCTAssertTrue(cpu["total_percent"] is NSNull)
        XCTAssertTrue(cpu["per_core_percent"] is NSNull)
        XCTAssertTrue(memory["used_bytes"] is NSNull)
        XCTAssertNil(memory["updated_at"])
        XCTAssertEqual(gpu["state"] as? String, "unavailable")
        XCTAssertEqual(gpu["reason"] as? String, "no gpu")
        XCTAssertTrue(gpu["utilization_percent"] is NSNull)
        XCTAssertEqual(apps["state"] as? String, "available")
        XCTAssertTrue(apps["top_cpu"] is NSNull)
        XCTAssertTrue(apps["top_impact"] is NSNull)
        XCTAssertTrue(apps["cpu_window_seconds"] is NSNull)
        XCTAssertEqual(memoryRows.first?["memory_bytes"] as? Int, 1_073_741_824)
        XCTAssertTrue(memoryRows.first?["cpu_percent"] is NSNull)
        XCTAssertTrue(memoryRows.first?["impact_score"] is NSNull)
    }

    func testFansJSONIncludesSparseIndicesNullBoundsAndDiagnostics() throws {
        let fans = FanSnapshot(fans: [
            FanReading(index: 1, rpm: 3200, minimumRPM: 1200, maximumRPM: 5200),
            FanReading(index: 3, rpm: 0, minimumRPM: nil, maximumRPM: nil)
        ])
        let sample = FanSample(metric: TestSnapshots.available(fans), diagnostics: TestSnapshots.diagnostics)
        let object = try jsonObject(CLIJSON.fans(sample))
        let rows = try XCTUnwrap(object["fans"] as? [[String: Any]])
        let diagnostics = try XCTUnwrap(object["diagnostics"] as? [String: Any])

        XCTAssertEqual(object["schema_version"] as? Int, 2)
        XCTAssertEqual(object["state"] as? String, "available")
        XCTAssertEqual(rows.compactMap { $0["index"] as? Int }, [1, 3])
        XCTAssertEqual(rows[0]["rpm"] as? Int, 3200)
        XCTAssertEqual(rows[0]["min_rpm"] as? Int, 1200)
        XCTAssertEqual(rows[0]["max_rpm"] as? Int, 5200)
        XCTAssertEqual(rows[0]["range_percent"] as? Double, 50)
        XCTAssertEqual(rows[1]["activity"] as? String, "off")
        XCTAssertTrue(rows[1]["min_rpm"] is NSNull)
        XCTAssertTrue(rows[1]["max_rpm"] is NSNull)
        XCTAssertTrue(rows[1]["range_percent"] is NSNull)
        XCTAssertEqual(diagnostics["attempted_keys"] as? [String], ["FNum", "F0Ac", "F1Ac"])
        XCTAssertEqual(diagnostics["reported_fan_count"] as? Int, 2)
        XCTAssertTrue(CLIRenderer.fans(sample).contains("Fan 3: 0 RPM (Off)"))
    }

    func testJSONRoundsAppScoresAndCPUWindows() throws {
        let row = AppUsage(
            id: "app", name: "App", path: nil, processCount: 1,
            cpuPercent: 12.345, memoryBytes: 512, impactScore: 29.876
        )
        let apps = AppUsageSnapshot(
            topCPU: [row], topMemory: [row], topImpact: [row],
            visibility: ProcessVisibility(accessibleProcessCount: 1, inaccessibleProcessCount: 0), cpuWindow: 0.25468
        )
        let snapshot = TestSnapshots.system(apps: TestSnapshots.available(apps))
        let encoded = try jsonObject(CLIJSON.snapshot(snapshot))
        let rankings = try XCTUnwrap(encoded["apps"] as? [String: Any])

        XCTAssertEqual(rankings["cpu_window_seconds"] as? Double, 0.255)
        for key in ["top_cpu", "top_memory", "top_impact"] {
            try assertRoundedRow(in: rankings, key: key)
        }
        for sort in TopSort.allCases {
            let top = try jsonObject(CLIJSON.top(snapshot, sort: sort, limit: 1))
            XCTAssertEqual(top["sort"] as? String, sort.rawValue)
            XCTAssertEqual(top["cpu_window_seconds"] as? Double, 0.255)
            try assertRoundedRow(in: top, key: "apps")
        }
    }

    func testSnapshotJSONRoundsUptimeToOneDecimalPlace() throws {
        let snapshot = SystemSnapshot(
            chip: SystemSnapshot.empty.chip,
            cpu: .notSampled, memory: .notSampled, pressure: .notSampled, gpu: .notSampled, fans: .notSampled,
            fanDiagnostics: .none, apps: .notSampled,
            uptime: TestSnapshots.available(UptimeSnapshot(sinceBoot: 3661.24, awake: 3600.86)), updatedAt: TestSnapshots.updatedAt
        )
        let object = try jsonObject(CLIJSON.snapshot(snapshot))
        let uptime = try XCTUnwrap(object["uptime"] as? [String: Any])

        XCTAssertEqual(uptime["since_boot_seconds"] as? Double, 3661.2)
        XCTAssertEqual(uptime["awake_seconds"] as? Double, 3600.9)
    }

    func testJSONEncodesUnknownChipTopologyAsNull() throws {
        let object = try jsonObject(CLIJSON.snapshot(.empty))
        let cpu = try XCTUnwrap(object["cpu"] as? [String: Any])
        XCTAssertTrue(cpu["chip_name"] is NSNull)
        XCTAssertTrue(cpu["core_types"] is NSNull)
    }

    func testDashboardUsesColorForLoadsAndKernelMemoryPressure() throws {
        for (index, (load, pressure, color)) in [
            (0.59, MemoryPressure.critical, 31),
            (0.60, .warning, 33),
            (0.85, .normal, 32)
        ].enumerated() {
            let cpu = CPUSnapshot(total: load, user: load, system: 0, idle: 1 - load, nice: 0, perCore: [load])
            let gpu = GPUSnapshot(
                utilization: load, rendererUtilization: nil, tilerUtilization: nil,
                memoryBytes: nil, coreCount: nil, model: nil
            )
            let snapshot = TestSnapshots.system(
                cpu: TestSnapshots.available(cpu), gpu: TestSnapshots.available(gpu), pressure: TestSnapshots.available(pressure)
            )
            let output = CLIRenderer.dashboard(snapshot: snapshot, interval: 0.5, useBars: true, useColor: true)
            let lines = output.split(separator: "\n")
            let loadColor = [32, 33, 31][index]

            XCTAssertTrue(try XCTUnwrap(lines.first { $0.hasPrefix("CPU ") }).contains("\u{1B}[\(loadColor)m█"))
            XCTAssertTrue(try XCTUnwrap(lines.first { $0.hasPrefix("GPU ") }).contains("\u{1B}[\(loadColor)m█"))
            XCTAssertTrue(try XCTUnwrap(lines.first { $0.hasPrefix("Memory ") }).contains("\u{1B}[\(color)m█"))
            XCTAssertTrue(try XCTUnwrap(lines.first { $0.hasPrefix("Fans ") }).contains("\u{1B}[36m█"))
            XCTAssertTrue(output.contains("░"))
        }
    }

    func testDashboardSupportsBarsWithoutColorAndPlainOutput() {
        let environment = ["NO_COLOR": "1", "TERM": "xterm"]
        let useColor = CLIRenderer.allowsColor(environment: environment)
        let snapshot = TestSnapshots.system()
        let bars = CLIRenderer.dashboard(snapshot: snapshot, interval: 2, useBars: true, useColor: useColor)
        let plain = CLIRenderer.dashboard(snapshot: snapshot, interval: 2)

        XCTAssertFalse(useColor)
        XCTAssertFalse(CLIRenderer.allowsColor(environment: ["TERM": "dumb"]))
        XCTAssertTrue(CLIRenderer.allowsColor(environment: ["NO_COLOR": "", "TERM": "xterm"]))
        XCTAssertTrue(CLIRenderer.allowsColor(environment: ["TERM": "xterm"]))
        XCTAssertTrue(bars.contains("█"))
        XCTAssertTrue(bars.contains("░"))
        XCTAssertFalse(bars.contains("\u{1B}"))
        XCTAssertFalse(plain.contains("\u{1B}"))
        XCTAssertFalse(plain.contains("█"))
        XCTAssertFalse(CLIRenderer.plainSnapshot(snapshot: snapshot).contains("\u{1B}"))
    }

    private func assertRoundedRow(in object: [String: Any], key: String) throws {
        let rows = try XCTUnwrap(object[key] as? [[String: Any]])
        let row = try XCTUnwrap(rows.first)
        XCTAssertEqual(row["cpu_percent"] as? Double, 12.3)
        XCTAssertEqual(row["impact_score"] as? Double, 29.9)
    }

    private func jsonObject(_ json: String) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
    }
}

final class CLIArgumentTests: XCTestCase {
    func testDefaultCommandIsDashboard() throws {
        let command = try MenuStatCommand.parseAsRoot([])
        XCTAssertTrue(command is Dashboard)
    }

    func testParsesSnapshotJSON() throws {
        let command = try MenuStatCommand.parseAsRoot(["snapshot", "--json", "--instant"])
        let snapshot = try XCTUnwrap(command as? Snapshot)
        XCTAssertTrue(snapshot.json)
        XCTAssertTrue(snapshot.instant)
    }

    func testParsesTopOptions() throws {
        let command = try MenuStatCommand.parseAsRoot(["top", "--by", "memory", "--limit", "5", "--json"])
        let top = try XCTUnwrap(command as? Top)
        XCTAssertEqual(top.by, .memory)
        XCTAssertEqual(top.limit, 5)
        XCTAssertTrue(top.json)
    }

    func testRejectsInvalidTopLimit() throws {
        XCTAssertThrowsError(try Top.parse(["--limit", "0"]))
    }

    func testRejectsInvalidDashboardInterval() throws {
        XCTAssertThrowsError(try Dashboard.parse(["--interval", "0"]))
        XCTAssertThrowsError(try Dashboard.parse(["--interval", "inf"]))
    }
}
