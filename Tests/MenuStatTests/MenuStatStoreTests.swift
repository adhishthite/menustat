import MenuStatCore
import XCTest
@testable import MenuStatApp

/// Records every telemetry call and sleep in order, and ends a sleep only when the test says so.
private actor LoopRecorder: TelemetryProviding {
    enum Event: Equatable {
        case prime(TelemetrySubsystems)
        case sample(TelemetrySubsystems)
        case sleep(Duration, Duration)
    }

    private(set) var events: [Event] = []
    private(set) var peakCallsInFlight = 0
    private var callsInFlight = 0
    private var snapshot = TestSnapshots.system()
    private var holdsSamples = false
    private var heldSamples: [CheckedContinuation<Void, Never>] = []
    private var sleepers: [UUID: CheckedContinuation<Void, any Error>] = [:]

    var sleeperCount: Int { sleepers.count }
    var heldSampleCount: Int { heldSamples.count }

    func prime(_ subsystems: TelemetrySubsystems) async {
        events.append(.prime(subsystems))
    }

    func sample(_ subsystems: TelemetrySubsystems) async -> SystemSnapshot {
        events.append(.sample(subsystems))
        callsInFlight += 1
        peakCallsInFlight = max(peakCallsInFlight, callsInFlight)
        if holdsSamples {
            await withCheckedContinuation { heldSamples.append($0) }
        }
        callsInFlight -= 1
        return snapshot
    }

    func sleep(_ duration: Duration, _ tolerance: Duration) async throws {
        events.append(.sleep(duration, tolerance))
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { sleepers[id] = $0 }
        } onCancel: {
            Task { await self.cancelSleep(id) }
        }
    }

    private func cancelSleep(_ id: UUID) {
        sleepers.removeValue(forKey: id)?.resume(throwing: CancellationError())
    }

    func wake() {
        let waiting = sleepers.values
        sleepers = [:]
        for sleeper in waiting {
            sleeper.resume()
        }
    }

    func use(_ snapshot: SystemSnapshot) {
        self.snapshot = snapshot
    }

    func holdSamples() {
        holdsSamples = true
    }

    func releaseSamples() {
        holdsSamples = false
        let held = heldSamples
        heldSamples = []
        for sample in held {
            sample.resume()
        }
    }

    func clearEvents() {
        events = []
    }
}

@MainActor
final class MenuStatStoreTests: XCTestCase {
    private let recorder = LoopRecorder()
    private let clock = TestClock()

    private func makeStore(primary: MetricKind = .cpu) throws -> MenuStatStore {
        let preferences = try DisplayPreferences(defaults: makeIsolatedDefaults())
        preferences.setPrimaryMetric(primary)
        let recorder = recorder
        let clock = clock
        let store = MenuStatStore(
            telemetry: recorder, preferences: preferences, now: { clock.now }, sleep: { try await recorder.sleep($0, $1) }
        )
        addTeardownBlock { @MainActor in store.stop() }
        return store
    }

    /// Yields until the condition holds. The limit only ends a failing test.
    private func waitUntil(_ condition: () async -> Bool, file: StaticString = #filePath, line: UInt = #line) async throws {
        for _ in 0..<5000 {
            if await condition() { return }
            try await Task.sleep(for: .milliseconds(1))
        }
        XCTFail("Condition was not met", file: file, line: line)
    }

    private func waitForSleep(file: StaticString = #filePath, line: UInt = #line) async throws {
        try await waitUntil({ await recorder.sleeperCount == 1 }, file: file, line: line)
    }

    /// Ends the current sleep and waits for the loop to reach the next one.
    private func tick(file: StaticString = #filePath, line: UInt = #line) async throws {
        let sleeps = await recorder.events.count
        await recorder.wake()
        try await waitUntil({
            let count = await recorder.events.count
            let sleeping = await recorder.sleeperCount
            return count > sleeps && sleeping == 1
        }, file: file, line: line)
    }

    func testHiddenPlanSamplesOnlyThePrimaryMetric() throws {
        let expected: [(MetricKind, TelemetrySubsystems)] = [
            (.cpu, .cpu), (.memory, .memory), (.pressure, .pressure), (.gpu, .gpu), (.fans, .fans)
        ]
        for (metric, subsystems) in expected {
            let store = try makeStore(primary: metric)
            XCTAssertEqual(store.plan, SamplingPlan(subsystems: subsystems, interval: .balanced, isInteractive: false), metric.rawValue)
        }
    }

    func testPanelPlanFollowsVisibleSections() throws {
        let store = try makeStore(primary: .cpu)
        for section in [MetricKind.memory, .gpu, .fans] {
            store.preferences.setVisible(false, for: section)
        }
        store.preferences.refreshInterval = .live
        store.setPanelVisible(true)

        // Pressure detail shows memory pages, so pressure brings memory with it.
        XCTAssertEqual(
            store.plan,
            SamplingPlan(subsystems: [.cpu, .pressure, .memory, .apps, .uptime], interval: .live, isInteractive: true)
        )
        store.preferences.setVisible(false, for: .pressure)
        XCTAssertEqual(store.plan?.subsystems, [.cpu, .apps, .uptime])
        // Choosing a hidden section as the menu bar metric shows it again.
        store.preferences.setPrimaryMetric(.gpu)
        XCTAssertTrue(store.preferences.isVisible(.gpu))
        XCTAssertEqual(store.plan?.subsystems, [.cpu, .gpu, .apps, .uptime])
    }

    func testMenuPlanAddsWhatTheMenuShows() throws {
        let store = try makeStore(primary: .cpu)
        store.setMenuOpen(true)

        XCTAssertEqual(
            store.plan,
            SamplingPlan(subsystems: [.cpu, .memory, .gpu, .pressure, .fans, .apps], interval: .balanced, isInteractive: true)
        )
        store.setPanelVisible(true)
        XCTAssertEqual(store.plan?.subsystems, .all)
        store.setMenuOpen(false)
        store.setPanelVisible(false)
        XCTAssertEqual(store.plan?.subsystems, .cpu)
    }

    func testPrologueSamplesInstantMetricsThenPrimesThenSamplesEverything() async throws {
        let store = try makeStore()
        store.setPanelVisible(true)
        store.start()
        try await waitForSleep()
        try await tick()

        let full = TelemetrySubsystems.all
        let prologue = await recorder.events
        XCTAssertEqual(prologue, [
            .sample(full.subtracting(.deltaBased)),
            .prime(.deltaBased),
            .sleep(.milliseconds(250), .milliseconds(25)),
            .sample(full),
            .sleep(.seconds(5), .milliseconds(500))
        ])
    }

    func testHiddenLoopUsesTwentyPercentTolerance() async throws {
        let store = try makeStore(primary: .memory)
        store.preferences.refreshInterval = .quiet
        store.start()
        try await waitForSleep()
        try await tick()

        let events = await recorder.events
        XCTAssertEqual(events, [
            .sample(.memory),
            .sleep(.seconds(30), .seconds(6)),
            .sample(.memory),
            .sleep(.seconds(30), .seconds(6))
        ])
    }

    func testHiddenCPULoopPrimesWithoutAnInstantSample() async throws {
        let store = try makeStore()
        store.start()
        try await waitForSleep()
        try await tick()

        let events = await recorder.events
        XCTAssertEqual(events, [
            .prime(.cpu),
            .sleep(.milliseconds(250), .milliseconds(25)),
            .sample(.cpu),
            .sleep(.seconds(5), .seconds(1))
        ])
    }

    func testRapidOpenAndCloseLeavesOneLoop() async throws {
        let store = try makeStore(primary: .memory)
        await recorder.holdSamples()
        store.start()
        try await waitUntil { await recorder.heldSampleCount == 1 }

        for _ in 0..<5 {
            store.setPanelVisible(true)
            store.setPanelVisible(false)
        }
        store.setPanelVisible(true)
        try await Task.sleep(for: .milliseconds(20))
        // Every newer loop waits for the one that is still inside a sample.
        let whileHeld = await recorder.events
        XCTAssertEqual(whileHeld, [.sample(.memory)])

        await recorder.releaseSamples()
        try await waitForSleep()
        try await tick()
        try await tick()

        let peak = await recorder.peakCallsInFlight
        let sleepers = await recorder.sleeperCount
        XCTAssertEqual(peak, 1)
        XCTAssertEqual(sleepers, 1)
    }

    func testPreferenceChangeRestartsTheLoop() async throws {
        let store = try makeStore(primary: .memory)
        store.start()
        try await waitForSleep()

        store.preferences.setPrimaryMetric(.gpu)

        try await waitUntil { await recorder.events.contains(.sample(.gpu)) }
        try await waitForSleep()
    }

    func testPauseStopsSamplingUntilEveryReasonClears() async throws {
        let store = try makeStore()
        store.start()
        try await waitForSleep()

        store.pause(.system)
        store.pause(.display)
        XCTAssertNil(store.plan)
        try await waitUntil { await recorder.sleeperCount == 0 }
        await recorder.clearEvents()

        store.resume(.system)
        XCTAssertNil(store.plan)
        XCTAssertEqual(store.pauses, .display)
        try await Task.sleep(for: .milliseconds(20))
        let whilePaused = await recorder.events
        XCTAssertEqual(whilePaused, [])

        store.resume(.display)
        try await waitForSleep()
        let resumed = await recorder.events
        XCTAssertEqual(resumed.first, .prime(.cpu))
    }

    func testOpeningThePanelClearsAllPauses() async throws {
        let store = try makeStore()
        store.start()
        store.pause(.system)
        store.pause(.display)

        store.setPanelVisible(true)

        XCTAssertEqual(store.pauses, [])
        try await waitForSleep()
    }

    func testOpeningTheMenuClearsAllPausesAndResumesSampling() async throws {
        let store = try makeStore()
        store.start()
        try await waitForSleep()
        store.pause(.system)
        store.pause(.display)
        try await waitUntil { await recorder.sleeperCount == 0 }
        await recorder.clearEvents()

        store.setMenuOpen(true)

        XCTAssertEqual(store.pauses, [])
        try await waitForSleep()
        let events = await recorder.events
        let menu: TelemetrySubsystems = [.cpu, .memory, .gpu, .pressure, .fans, .apps]
        XCTAssertEqual(events.first, .sample(menu.subtracting(.deltaBased)))
    }

    func testDroppingAStartedStoreEndsItsLoop() async throws {
        let recorder = recorder
        let preferences = try DisplayPreferences(defaults: makeIsolatedDefaults())
        // Not from `makeStore`: its teardown block would keep the store alive and stop it.
        var store: MenuStatStore? = MenuStatStore(
            telemetry: recorder, preferences: preferences, sleep: { try await recorder.sleep($0, $1) }
        )
        weak var released: MenuStatStore?
        released = store
        store?.start()
        try await waitForSleep()

        store = nil

        try await waitUntil { released == nil }
        try await waitUntil { await recorder.sleeperCount == 0 }
        await recorder.clearEvents()
        preferences.setPrimaryMetric(.gpu)
        try await Task.sleep(for: .milliseconds(20))
        let events = await recorder.events
        XCTAssertEqual(events, [])
    }

    func testStopEndsTheLoop() async throws {
        let store = try makeStore()
        store.start()
        try await waitForSleep()

        store.stop()
        try await waitUntil { await recorder.sleeperCount == 0 }
        await recorder.clearEvents()
        store.setPanelVisible(true)
        try await Task.sleep(for: .milliseconds(20))

        let events = await recorder.events
        XCTAssertEqual(events, [])
    }

    func testHistoryGrowsOnlyForNewReadings() async throws {
        let store = try makeStore(primary: .memory)
        store.start()
        try await waitForSleep()
        XCTAssertEqual(store.cpuHistory.count, 1)

        try await tick()
        XCTAssertEqual(store.cpuHistory.count, 1)
        XCTAssertEqual(store.memoryHistory.count, 1)
        XCTAssertEqual(store.gpuHistory.count, 1)

        let later = TestSnapshots.updatedAt + 5
        await recorder.use(TestSnapshots.system(
            cpu: Metric(.available(TestSnapshots.cpu), updatedAt: later),
            memory: Metric(.unavailable(reason: "no memory"), updatedAt: later)
        ))
        try await tick()

        XCTAssertEqual(store.cpuHistory.elements, [
            MetricPoint(date: TestSnapshots.updatedAt, value: TestSnapshots.cpu.total),
            MetricPoint(date: later, value: TestSnapshots.cpu.total)
        ])
        XCTAssertEqual(store.memoryHistory.count, 1)
        XCTAssertEqual(store.gpuHistory.count, 1)
        XCTAssertEqual(store.cpuHistory.capacity, 120)
    }

    func testMenuBarTextNamesOnlyThePrimaryMetric() async throws {
        let store = try makeStore()
        XCTAssertEqual(store.menuBarTitle, "--")
        XCTAssertEqual(store.menuBarToolTip, "MenuStat: CPU warming up")

        store.start()
        try await waitForSleep()
        try await tick()

        let total = TestSnapshots.cpu.total.percentString
        XCTAssertEqual(store.menuBarTitle, total)
        XCTAssertEqual(store.menuBarToolTip, "MenuStat: CPU \(total)")
        store.preferences.setPrimaryMetric(.pressure)
        XCTAssertEqual(store.menuBarTitle, "OK")
        XCTAssertEqual(store.menuBarToolTip, "MenuStat: Memory pressure Normal")
    }

    func testReadingsExpireAfterTwoIntervalsUntilFreshDataArrives() async throws {
        let store = try makeStore()
        store.start()
        try await waitForSleep()
        try await tick()
        store.stop()

        clock.advance(seconds: 10)
        store.expireStaleMetrics()
        XCTAssertNotNil(store.snapshot.apps.value, "Exactly two intervals old is not stale")

        clock.advance(seconds: 1)
        store.setMenuOpen(true)
        XCTAssertNil(store.snapshot.cpu.value)
        XCTAssertNil(store.snapshot.pressure.value)
        XCTAssertEqual(store.snapshot.apps.menuRows(limit: 5), ["Sampling…"])
        XCTAssertEqual(store.menuBarTitle, "--")

        let fresh = Metric(.available(TestSnapshots.appUsage(count: 2)), updatedAt: clock.now)
        await recorder.use(TestSnapshots.system(apps: fresh))
        store.start()
        try await waitUntil { store.snapshot.apps.value != nil }
        XCTAssertEqual(store.snapshot.apps.menuRows(limit: 5).count, 2)
        // The sampler still carries the old CPU value, so publishing drops it.
        XCTAssertNil(store.snapshot.cpu.value)
    }

    func testOpeningThePanelDropsOldReadingsButKeepsAnUnavailableAnswer() async throws {
        let fanless = Metric<FanSnapshot>(.unavailable(reason: "No fans reported by SMC."), updatedAt: TestSnapshots.updatedAt)
        await recorder.use(TestSnapshots.system(fans: fanless))
        let store = try makeStore()
        store.start()
        try await waitForSleep()
        try await tick()
        store.stop()

        clock.advance(seconds: 3600)
        store.setPanelVisible(true)

        XCTAssertNil(store.snapshot.memory.value)
        XCTAssertTrue(store.snapshot.memory.isWarming)
        XCTAssertEqual(store.snapshot.fans.unavailableReason, "No fans reported by SMC.")
    }
}
