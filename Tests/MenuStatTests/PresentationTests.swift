import MenuStatCore
import ServiceManagement
import XCTest
@testable import MenuStatApp

/// The words and numbers that the menu bar, menu and panel show.
@MainActor
final class PresentationTests: XCTestCase {
    private func fans(_ rpm: Int...) -> Metric<FanSnapshot> {
        TestSnapshots.available(FanSnapshot(fans: rpm.enumerated().map { index, speed in
            FanReading(index: index, rpm: speed, minimumRPM: 1200, maximumRPM: 5200)
        }))
    }

    private func app(_ id: String, name: String, path: String?, cpu: Double? = 1) -> AppUsage {
        AppUsage(id: id, name: name, path: path, processCount: 1, cpuPercent: cpu, memoryBytes: 1, impactScore: cpu)
    }

    func testMenuBarTitlesAndSymbolsCoverEveryMetric() {
        let snapshot = TestSnapshots.system()
        let titles = MetricKind.allCases.map { MenuBarLabel.title(for: $0, snapshot: snapshot) }

        XCTAssertEqual(titles, [
            TestSnapshots.cpu.total.percentString,
            TestSnapshots.memory.usedPercent.percentString,
            0.31.percentString,
            "OK",
            "3.2k"
        ])
        XCTAssertEqual(MenuBarLabel.title(for: .cpu, snapshot: .empty), "--")
        XCTAssertEqual(
            MetricKind.allCases.map(MenuBarLabel.symbolName(for:)),
            ["cpu", "memorychip", "square.stack.3d.up", "gauge.with.needle", "fanblades"]
        )
        for metric in MetricKind.allCases {
            let image = MenuBarLabel.symbolImage(for: metric)
            XCTAssertNotNil(image, "Expected SF Symbol for \(metric)")
            XCTAssertEqual(image?.isTemplate, true)
        }
    }

    func testMenuBarPressureAndFanForms() {
        for (level, title) in [(MemoryPressure.warning, "WARN"), (.critical, "CRIT")] {
            let snapshot = TestSnapshots.system(pressure: TestSnapshots.available(level))
            XCTAssertEqual(MenuBarLabel.title(for: .pressure, snapshot: snapshot), title)
        }
        for (speeds, title) in [(fans(0), "0"), (fans(999), "999"), (fans(1800, 2400), "2.4k")] {
            XCTAssertEqual(MenuBarLabel.title(for: .fans, snapshot: TestSnapshots.system(fans: speeds)), title)
        }
    }

    func testSpokenTitlesUseFullWords() {
        let snapshot = TestSnapshots.system(pressure: TestSnapshots.available(.critical))

        XCTAssertEqual(MenuBarLabel.spoken(for: .pressure, snapshot: snapshot), "MenuStat: Memory pressure Critical")
        XCTAssertEqual(
            MenuBarLabel.spoken(for: .memory, snapshot: snapshot),
            "MenuStat: Memory \(TestSnapshots.memory.usedPercent.percentString)"
        )
        XCTAssertEqual(MenuBarLabel.spoken(for: .gpu, snapshot: .empty), "MenuStat: GPU warming up")
    }

    func testTilesDifferentiateWarmingPartialGPUAndKernelPressure() {
        let gpu = GPUSnapshot(
            utilization: nil, rendererUtilization: 0.42, tilerUtilization: nil, memoryBytes: nil, coreCount: nil, model: nil
        )
        let snapshot = TestSnapshots.system(
            cpu: .notSampled,
            gpu: TestSnapshots.available(gpu),
            pressure: TestSnapshots.available(.warning)
        )

        XCTAssertEqual(MetricKind.cpu.tileValue(snapshot), "--")
        XCTAssertEqual(MetricKind.cpu.tileCaption(snapshot), "Warming up")
        XCTAssertEqual(MetricKind.gpu.tileValue(snapshot), "--")
        XCTAssertNil(MetricKind.gpu.progress(snapshot))
        XCTAssertEqual(MetricKind.pressure.tileValue(snapshot), "Warning")
        XCTAssertEqual(MetricKind.pressure.tileCaption(snapshot), "Level 2 of 3")
        XCTAssertEqual(MetricKind.pressure.progress(snapshot), 2.0 / 3)
        XCTAssertEqual(MetricKind.pressure.tint(snapshot).nsColor, Theme.pressure.nsColor)
        XCTAssertEqual(MetricKind.pressure.tint(TestSnapshots.system()).nsColor, Theme.memory.nsColor)
    }

    func testFanlessMacReadsAsNoFansAndNotAsAFailure() {
        let base = TestSnapshots.system(fans: Metric(.unavailable(reason: "No fans reported by SMC."), updatedAt: Date()))
        let fanless = SystemSnapshot(
            chip: base.chip, cpu: base.cpu, memory: base.memory, pressure: base.pressure, gpu: base.gpu, fans: base.fans,
            fanDiagnostics: FanDiagnostics(source: "test", attemptedKeys: [], reportedFanCount: 0),
            apps: base.apps, uptime: base.uptime, updatedAt: base.updatedAt
        )

        XCTAssertEqual(MetricKind.fans.tileCaption(fanless), "No fans")
        XCTAssertEqual(MetricKind.fans.menuRow(fanless), "Fans: None")
        XCTAssertEqual(MetricKind.fans.tileCaption(base), "Unavailable")
    }

    func testMenuRowsUseSamplingUntilAReadingExists() {
        XCTAssertEqual(MetricKind.pressure.menuRow(.empty), "Pressure: Sampling…")
        XCTAssertEqual(MetricKind.pressure.menuRow(TestSnapshots.system()), "Pressure: Normal")

        let waiting = Metric<AppUsageSnapshot>.notSampled
        let noBaseline = TestSnapshots.available(TestSnapshots.appUsage(count: 3, cpuWindow: nil))
        let failed = Metric<AppUsageSnapshot>(.unavailable(reason: "denied"), updatedAt: Date())
        XCTAssertEqual(waiting.menuRows(limit: 5), ["Sampling…"])
        XCTAssertEqual(noBaseline.menuRows(limit: 5), ["Sampling…"])
        XCTAssertEqual(failed.menuRows(limit: 5), ["Unavailable"])
        XCTAssertEqual(TestSnapshots.available(TestSnapshots.appUsage(count: 0)).menuRows(limit: 5), ["No app usage yet."])
        XCTAssertEqual(TestSnapshots.available(TestSnapshots.appUsage(count: 8)).menuRows(limit: 5).count, 5)
    }

    func testSmallCPULoadNeverReadsAsZero() {
        let belowOne = "<\(0.01.percentString)"

        XCTAssertEqual(app("a", name: "a", path: nil, cpu: 0.01).cpuLabel, belowOne)
        XCTAssertEqual(app("a", name: "a", path: nil, cpu: 0.4).cpuLabel, belowOne)
        XCTAssertEqual(app("a", name: "a", path: nil, cpu: 0).cpuLabel, 0.0.percentString)
        XCTAssertEqual(app("a", name: "a", path: nil, cpu: 0.9).cpuLabel, 0.01.percentString)
        XCTAssertEqual(app("a", name: "a", path: nil, cpu: nil).cpuLabel, "--")
    }

    func testBarsScaleToTheLargestValueEvenBelowOne() {
        XCTAssertEqual(AppRows.barRatio(0.4, maximum: 0.4), 1)
        XCTAssertEqual(AppRows.barRatio(0.2, maximum: 0.4), 0.5)
        XCTAssertEqual(AppRows.barRatio(0, maximum: 0), 0)
    }

    func testOnlyAppsThatShareANameShowTheirFolder() {
        let apps = [
            app("1", name: "node", path: "/Users/me/work/api/bin/node"),
            app("2", name: "node", path: "/opt/homebrew/bin/node"),
            app("3", name: "Safari", path: "/Applications/Safari.app"),
            app("4", name: "helper", path: nil),
            app("5", name: "helper", path: "/Users/menu/helper")
        ]

        XCTAssertEqual(AppRows.folders(for: apps, home: "/Users/me"), [
            "1": "~/work/api/bin",
            "2": "/opt/homebrew/bin",
            "5": "/Users/menu"
        ])
    }

    func testTrendKeepsOnlyTheNewestContiguousRun() {
        let start = TestSnapshots.updatedAt
        let points = [0, 30, 200, 245, 290].map { MetricPoint(date: start + TimeInterval($0), value: 0.5) }

        let run = Trend.trailingRun(points, asOf: start + 290)

        XCTAssertEqual(run, Array(points[2...]))
        XCTAssertEqual(Trend.spanLabel(run), "Last 1m 30s")
        XCTAssertEqual(Trend.spanLabel(Array(points[3...])), "Last 45s")
        // Exactly 90 seconds is not a gap.
        XCTAssertEqual(Trend.trailingRun(points, asOf: start + 380).count, 3)
        XCTAssertEqual(Trend.trailingRun(points, asOf: start + 381), [])
        XCTAssertEqual(Trend.trailingRun([], asOf: start), [])
    }

    func testCoreGroupsPutPerformanceFirstAndKeepLogicalSlots() {
        let types: [CPUCoreType] = [.efficiency, .efficiency, .performance, .performance]

        let groups = CoreGroup.groups(values: [0.1, 0.2, 0.3, 0.4], types: types)

        XCTAssertEqual(groups.map(\.type), [.performance, .efficiency])
        XCTAssertEqual(groups.flatMap(\.cores).map(\.slot), [2, 3, 0, 1])
        XCTAssertEqual(groups.flatMap(\.cores).map(\.label), ["P0", "P1", "E0", "E1"])
        XCTAssertEqual(groups.flatMap(\.cores).map(\.value), [0.3, 0.4, 0.1, 0.2])

        let unknown = CoreGroup.groups(values: [0.1, 0.2], types: [])
        XCTAssertEqual(unknown.map(\.title), ["Cores"])
        XCTAssertEqual(unknown.flatMap(\.cores).map(\.label), ["0", "1"])
    }

    func testLaunchAtLoginReportsApprovalAndErrors() {
        let service = FakeLoginItem()
        service.statusAfterRegister = .requiresApproval
        var openedSettings = 0
        let controller = LaunchAtLoginController(service: service) { openedSettings += 1 }

        controller.setRegistered(true)
        XCTAssertTrue(controller.isRegistered)
        XCTAssertTrue(controller.needsApproval)
        controller.openLoginItems()
        XCTAssertEqual(openedSettings, 1)

        // Turning it off removes the pending item and does not register again.
        controller.setRegistered(false)
        XCTAssertFalse(controller.isRegistered)
        XCTAssertEqual([service.registerCount, service.unregisterCount], [1, 1])

        service.error = CocoaError(.featureUnsupported)
        controller.setRegistered(true)
        XCTAssertNotNil(controller.errorMessage)
        XCTAssertFalse(controller.isRegistered)

        service.error = nil
        service.statusAfterRegister = .enabled
        controller.setRegistered(true)
        XCTAssertNil(controller.errorMessage)
        XCTAssertEqual(controller.status, .enabled)
    }

    func testSingleInstanceFindsOnlyAnotherBundledCopy() {
        let own = SingleInstance.Instance(processIdentifier: 10, bundlePath: "/Applications/MenuStat.app")
        let other = SingleInstance.Instance(processIdentifier: 11, bundlePath: "/tmp/MenuStat.app")

        func conflict(_ identifier: String?, _ running: [SingleInstance.Instance]) -> SingleInstance.Instance? {
            SingleInstance.otherInstance(bundleIdentifier: identifier, currentProcessIdentifier: 10) { _ in running }
        }

        XCTAssertEqual(conflict("com.example.MenuStat", [own, other]), other)
        XCTAssertNil(conflict("com.example.MenuStat", [own]))
        XCTAssertNil(conflict(nil, [own, other]), "An unbundled binary is never checked")
    }
}
