/// CPU load between two reads of the per-core tick counters.
final class CPUCollector {
    private let host: any HostStatisticsProviding
    private let time: any TimeSource
    private let coreTypes: [CPUCoreType]
    private var baseline: [CoreTicks]?
    /// The last result of a successful read.
    private var latest: Metric<CPUSnapshot> = .notSampled

    init(host: any HostStatisticsProviding, time: any TimeSource, coreTypes: [CPUCoreType]) {
        self.host = host
        self.time = time
        self.coreTypes = coreTypes
    }

    /// The next sample is `.warming`.
    func discardBaseline() {
        baseline = nil
    }

    func sample() -> Metric<CPUSnapshot> {
        let ticks: [CoreTicks]
        do throws(TelemetryError) {
            ticks = try host.coreTicks()
        } catch {
            // The baseline stays, so the next successful read measures from it.
            return Metric(.unavailable(reason: error.reason), updatedAt: time.wallDate())
        }
        guard !ticks.isEmpty else {
            return Metric(.unavailable(reason: "No processor load data"), updatedAt: time.wallDate())
        }

        guard let previous = baseline, previous.count == ticks.count else {
            baseline = ticks
            latest = Metric(.warming, updatedAt: time.wallDate())
            return latest
        }

        let deltas = zip(ticks, previous).map { TickDelta(current: $0, previous: $1) }
        let sum = deltas.reduce(TickDelta(), +)
        // No elapsed ticks is not 0% load. Keep the baseline so the interval can grow.
        guard sum.all > 0 else { return latest }
        baseline = ticks

        let all = Double(sum.all)
        let perCore = deltas.map(\.busyFraction)
        let snapshot = CPUSnapshot(
            total: sum.busyFraction,
            user: Double(sum.user) / all,
            system: Double(sum.system) / all,
            idle: Double(sum.idle) / all,
            nice: Double(sum.nice) / all,
            perCore: perCore,
            coreTypes: coreTypes.count == perCore.count ? coreTypes : []
        )
        latest = Metric(.available(snapshot), updatedAt: time.wallDate())
        return latest
    }
}

private struct TickDelta {
    var user: UInt64 = 0
    var system: UInt64 = 0
    var idle: UInt64 = 0
    var nice: UInt64 = 0

    var all: UInt64 { user + system + idle + nice }
    var busyFraction: Double { all > 0 ? Double(all - idle) / Double(all) : 0 }

    static func + (lhs: TickDelta, rhs: TickDelta) -> TickDelta {
        TickDelta(user: lhs.user + rhs.user, system: lhs.system + rhs.system, idle: lhs.idle + rhs.idle, nice: lhs.nice + rhs.nice)
    }
}

extension TickDelta {
    /// The 32-bit counters wrap, so each difference wraps too.
    init(current: CoreTicks, previous: CoreTicks) {
        self.init(
            user: UInt64(current.user &- previous.user),
            system: UInt64(current.system &- previous.system),
            idle: UInt64(current.idle &- previous.idle),
            nice: UInt64(current.nice &- previous.nice)
        )
    }
}
