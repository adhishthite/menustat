import Foundation
import MenuStatCore
import Observation

struct MetricPoint: Sendable, Equatable {
    let date: Date
    let value: Double
}

/// Why sampling is stopped. The reasons are independent, so each one is cleared on its own.
struct PauseReasons: OptionSet, Sendable {
    let rawValue: UInt8

    static let system = PauseReasons(rawValue: 1 << 0)
    static let display = PauseReasons(rawValue: 1 << 1)
}

struct SamplingPlan: Equatable, Sendable {
    let subsystems: TelemetrySubsystems
    let interval: RefreshInterval
    let isInteractive: Bool
}

protocol TelemetryProviding: Sendable {
    func prime(_ subsystems: TelemetrySubsystems) async
    func sample(_ subsystems: TelemetrySubsystems) async -> SystemSnapshot
}

extension TelemetryActor: TelemetryProviding {}

/// The app's state: the latest readings, their history, and the one loop that refreshes them.
@MainActor
@Observable
final class MenuStatStore {
    typealias Sleep = @Sendable (_ duration: Duration, _ tolerance: Duration) async throws -> Void

    static let historyCapacity = 120
    /// The time between the two reads of the first CPU and app values.
    static let primeDelay = Duration.milliseconds(250)

    private(set) var snapshot = SystemSnapshot.empty
    private(set) var cpuHistory = RingBuffer<MetricPoint>(capacity: historyCapacity)
    private(set) var memoryHistory = RingBuffer<MetricPoint>(capacity: historyCapacity)
    private(set) var gpuHistory = RingBuffer<MetricPoint>(capacity: historyCapacity)
    private(set) var isPanelVisible = false
    private(set) var isMenuOpen = false
    private(set) var pauses: PauseReasons = []
    let preferences: DisplayPreferences

    @ObservationIgnored private let telemetry: any TelemetryProviding
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private let sleep: Sleep
    @ObservationIgnored private var isRunning = false
    @ObservationIgnored private var activePlan: SamplingPlan?
    /// Kept after cancellation, so the next loop can wait for it to finish.
    @ObservationIgnored private var loopTask: Task<Void, Never>?
    @ObservationIgnored private var planObservation: Task<Void, Never>?

    init(
        telemetry: any TelemetryProviding,
        preferences: DisplayPreferences,
        now: @escaping @Sendable () -> Date = { Date() },
        sleep: @escaping Sleep = { try await Task.sleep(for: $0, tolerance: $1, clock: .continuous) }
    ) {
        self.telemetry = telemetry
        self.preferences = preferences
        self.now = now
        self.sleep = sleep
    }

    deinit {
        loopTask?.cancel()
        planObservation?.cancel()
    }

    /// What to sample and how often. `nil` while paused.
    var plan: SamplingPlan? {
        guard pauses.isEmpty else { return nil }

        var subsystems: TelemetrySubsystems
        if isPanelVisible {
            let visible = preferences.visibleSections
            subsystems = visible.reduce(into: [preferences.primaryMetric.subsystem, .apps, .uptime]) { $0.formUnion($1.subsystem) }
            // Pressure detail also shows memory pages.
            if visible.contains(.pressure) { subsystems.insert(.memory) }
        } else {
            subsystems = preferences.primaryMetric.subsystem
        }
        if isMenuOpen {
            subsystems.formUnion([.cpu, .memory, .gpu, .pressure, .fans, .apps])
        }
        return SamplingPlan(subsystems: subsystems, interval: preferences.refreshInterval, isInteractive: isPanelVisible || isMenuOpen)
    }

    var menuBarTitle: String {
        MenuBarLabel.title(for: preferences.primaryMetric, snapshot: snapshot)
    }

    /// Names only the primary metric, because a hidden app samples no other.
    var menuBarToolTip: String {
        MenuBarLabel.spoken(for: preferences.primaryMetric, snapshot: snapshot)
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        // Preference changes alter the plan without passing through a method of this class.
        planObservation = Task { [weak self] in
            let plans = Observations { [weak self] in self?.plan }
            for await _ in plans {
                guard let self else { break }
                reschedule()
            }
        }
        reschedule()
    }

    func stop() {
        isRunning = false
        planObservation?.cancel()
        planObservation = nil
        loopTask?.cancel()
        activePlan = nil
    }

    func setPanelVisible(_ visible: Bool) {
        // Someone is looking at the panel, so a missed wake notification must not freeze it.
        if visible {
            pauses = []
            expireStaleMetrics()
        }
        isPanelVisible = visible
        reschedule()
    }

    func setMenuOpen(_ open: Bool) {
        // As for the panel: an open menu must not stay frozen after a missed wake notification.
        if open {
            pauses = []
            expireStaleMetrics()
        }
        isMenuOpen = open
        reschedule()
    }

    func pause(_ reason: PauseReasons) {
        pauses.formUnion(reason)
        reschedule()
    }

    func resume(_ reason: PauseReasons) {
        pauses.subtract(reason)
        reschedule()
    }

    /// Drops readings older than two refresh intervals, so the panel and menu never present old data as current.
    func expireStaleMetrics() {
        snapshot = withoutStaleMetrics(snapshot)
    }

    private func withoutStaleMetrics(_ snapshot: SystemSnapshot) -> SystemSnapshot {
        let cutoff = now().addingTimeInterval(-2 * preferences.refreshInterval.rawValue)
        // Only readings go stale. A cached "unavailable" answer keeps its first date and still holds, as for a fanless Mac.
        func fresh<Value>(_ metric: Metric<Value>) -> Metric<Value> {
            if metric.value != nil, let updatedAt = metric.updatedAt, updatedAt < cutoff { return .notSampled }
            return metric
        }
        return SystemSnapshot(
            chip: snapshot.chip, cpu: fresh(snapshot.cpu), memory: fresh(snapshot.memory), pressure: fresh(snapshot.pressure),
            gpu: fresh(snapshot.gpu), fans: fresh(snapshot.fans), fanDiagnostics: snapshot.fanDiagnostics,
            apps: fresh(snapshot.apps), uptime: fresh(snapshot.uptime), updatedAt: snapshot.updatedAt
        )
    }

    /// Replaces the refresh loop if the plan changed.
    private func reschedule() {
        let plan = plan
        guard isRunning, plan != activePlan else { return }
        activePlan = plan
        loopTask?.cancel()
        guard let plan else { return }

        loopTask = Task(priority: plan.isInteractive ? .userInitiated : .utility) { [previous = loopTask, telemetry, sleep, weak self] in
            // A cancelled loop can still be inside a sample. Two loops must not interleave.
            await previous?.value
            guard !Task.isCancelled else { return }
            await Self.run(plan, telemetry: telemetry, sleep: sleep) { snapshot in
                guard let self else { return false }
                self.publish(snapshot)
                return true
            }
        }
    }

    /// Samples until cancelled, or until `publish` reports that the store is gone.
    /// Static, so the loop does not keep the store alive.
    private static func run(
        _ plan: SamplingPlan, telemetry: any TelemetryProviding, sleep: Sleep, publish: (SystemSnapshot) -> Bool
    ) async {
        // Instant metrics first. This sample drops delta baselines, so it must come before `prime`.
        let instant = plan.subsystems.subtracting(.deltaBased)
        if !instant.isEmpty {
            let snapshot = await telemetry.sample(instant)
            guard !Task.isCancelled, publish(snapshot) else { return }
        }

        do {
            let delta = plan.subsystems.intersection(.deltaBased)
            if !delta.isEmpty {
                await telemetry.prime(delta)
                try await sleep(primeDelay, primeDelay / 10)
                guard !Task.isCancelled else { return }
                let snapshot = await telemetry.sample(plan.subsystems)
                guard !Task.isCancelled, publish(snapshot) else { return }
            }

            let interval = Duration.seconds(plan.interval.rawValue)
            // A hidden app can give the system more room to coalesce wakeups.
            let tolerance = interval / (plan.isInteractive ? 10 : 5)
            while !Task.isCancelled {
                try await sleep(interval, tolerance)
                guard !Task.isCancelled else { return }
                let snapshot = await telemetry.sample(plan.subsystems)
                guard !Task.isCancelled, publish(snapshot) else { return }
            }
        } catch {
            // Only cancellation ends a sleep early.
        }
    }

    private func publish(_ sampled: SystemSnapshot) {
        // A sample carries the last value of every subsystem that it skipped.
        let snapshot = withoutStaleMetrics(sampled)
        self.snapshot = snapshot
        record(snapshot.cpu, in: \.cpuHistory) { $0.total }
        record(snapshot.memory, in: \.memoryHistory) { $0.usedPercent }
        record(snapshot.gpu, in: \.gpuHistory) { $0.utilization }
    }

    /// Adds a point only for a new reading, not for a value carried over from an earlier sample.
    private func record<Value>(
        _ metric: Metric<Value>,
        in history: ReferenceWritableKeyPath<MenuStatStore, RingBuffer<MetricPoint>>,
        value: (Value) -> Double?
    ) {
        guard let reading = metric.value.flatMap(value), let date = metric.updatedAt, self[keyPath: history].last?.date != date
        else { return }
        self[keyPath: history].append(MetricPoint(date: date, value: reading))
    }
}

private extension MetricKind {
    var subsystem: TelemetrySubsystems {
        switch self {
        case .cpu: .cpu
        case .memory: .memory
        case .gpu: .gpu
        case .pressure: .pressure
        case .fans: .fans
        }
    }
}
