import Darwin
import Foundation

/// Per-app CPU and memory rankings from two scans of the process list.
final class ProcessUsageCollector {
    private(set) var latest: Metric<AppUsageSnapshot> = .notSampled

    private let inspector: any ProcessInspecting
    private let time: any TimeSource
    private let totalMemory: UInt64
    private var baselines: [pid_t: Baseline] = [:]
    /// Start of the scan that recorded the baselines. `nil` if there is no baseline.
    private var previousScanUptime: UInt64?
    private var identities: [pid_t: CachedIdentity] = [:]

    init(inspector: any ProcessInspecting, time: any TimeSource, totalMemory: UInt64) {
        self.inspector = inspector
        self.time = time
        self.totalMemory = totalMemory
    }

    /// Records baselines only. A failed scan keeps the old ones.
    func prime() {
        _ = try? scan()
    }

    /// The next sample has no CPU values. `latest` stays.
    func discardBaseline() {
        baselines = [:]
        previousScanUptime = nil
    }

    func sample() -> Metric<AppUsageSnapshot> {
        do throws(TelemetryError) {
            let snapshot = try snapshot(of: scan())
            latest = Metric(.available(snapshot), updatedAt: time.wallDate())
        } catch {
            latest = Metric(.unavailable(reason: error.reason), updatedAt: time.wallDate())
        }
        return latest
    }

    /// Reads every process. Replaces the baselines only if uptime advanced since they were recorded.
    private func scan() throws(TelemetryError) -> Scan {
        let start = time.uptimeNanoseconds()
        let pids = try inspector.processIDs()
        let previousStart = previousScanUptime
        // Without elapsed time there is nothing to measure, and the old baselines are the better ones.
        let isStalled = previousStart.map { start <= $0 } ?? false

        var scan = Scan(window: isStalled ? nil : previousStart.map { Double(start - $0) / 1_000_000_000 })
        var newBaselines: [pid_t: Baseline] = [:]
        newBaselines.reserveCapacity(pids.count)

        for pid in pids {
            // Each process gets its own timestamp, because a scan is not instantaneous.
            let now = time.uptimeNanoseconds()
            switch inspector.read(pid) {
            case let .counters(counters):
                let percent = isStalled ? nil : cpuPercent(of: counters, at: now, baseline: baselines[pid], previousScan: previousStart)
                scan.processes.append(ScannedProcess(pid: pid, counters: counters, cpuPercent: percent))
                newBaselines[pid] = Baseline(startTicks: counters.startTicks, cpuTicks: counters.cpuTicks, uptime: now)
            case .denied:
                scan.deniedCount += 1
            case .exited:
                break
            }
        }

        if !isStalled {
            baselines = newBaselines
            previousScanUptime = start
        }
        identities = identities.filter { newBaselines[$0.key] != nil }
        return scan
    }

    /// 100 = one core. `nil` if there is nothing to measure from.
    private func cpuPercent(of counters: ProcessCounters, at now: UInt64, baseline: Baseline?, previousScan: UInt64?) -> Double? {
        if let baseline, baseline.startTicks == counters.startTicks {
            guard counters.cpuTicks >= baseline.cpuTicks else { return nil }
            return percent(ticks: counters.cpuTicks - baseline.cpuTicks, from: baseline.uptime, to: now)
        }
        // A process born after the last scan started with zero CPU time inside this window.
        guard let previousScan, time.timebase.nanoseconds(fromTicks: counters.startTicks) > previousScan else { return nil }
        return percent(ticks: counters.cpuTicks, from: previousScan, to: now)
    }

    private func percent(ticks: UInt64, from start: UInt64, to end: UInt64) -> Double? {
        guard end > start else { return nil }
        // Kernel CPU times are Mach ticks, not nanoseconds.
        return Double(time.timebase.nanoseconds(fromTicks: ticks)) / Double(end - start) * 100
    }

    private func identity(of process: ScannedProcess) -> AppIdentity.Identity {
        let counters = process.counters
        // `exec` keeps the start time and changes the UUID. PID reuse changes the start time.
        if let cached = identities[process.pid],
           cached.startTicks == counters.startTicks, cached.executableUUID == counters.executableUUID
        {
            return cached.identity
        }
        let path = inspector.executablePath(process.pid)
        let name = path?.isEmpty == false ? nil : inspector.processName(process.pid)
        let identity = AppIdentity.identity(pid: process.pid, path: path, processName: name)
        identities[process.pid] = CachedIdentity(
            startTicks: counters.startTicks, executableUUID: counters.executableUUID, identity: identity
        )
        return identity
    }

    private func snapshot(of scan: Scan) -> AppUsageSnapshot {
        var groups: [String: Group] = [:]
        for process in scan.processes {
            let identity = identity(of: process)
            var group = groups[identity.id] ?? Group(identity: identity)
            group.processCount += 1
            group.memoryBytes += process.counters.footprintBytes
            if let percent = process.cpuPercent {
                group.cpuPercent = (group.cpuPercent ?? 0) + percent
            }
            groups[identity.id] = group
        }

        let apps = groups.values.map(usage)
        return AppUsageSnapshot(
            topCPU: ranked(apps) { $0.cpuPercent },
            topMemory: ranked(apps) { $0.memoryBytes },
            topImpact: ranked(apps) { $0.impactScore },
            visibility: ProcessVisibility(accessibleProcessCount: scan.processes.count, inaccessibleProcessCount: scan.deniedCount),
            cpuWindow: scan.window
        )
    }

    private func usage(of group: Group) -> AppUsage {
        let memoryShare = totalMemory > 0 ? Double(group.memoryBytes) / Double(totalMemory) * 100 : 0
        return AppUsage(
            id: group.identity.id,
            name: group.identity.name,
            path: group.identity.path,
            processCount: group.processCount,
            cpuPercent: group.cpuPercent,
            memoryBytes: group.memoryBytes,
            impactScore: group.cpuPercent.map { $0 + 0.35 * memoryShare }
        )
    }

    /// Highest first, without groups that have no value. Name and ID break ties.
    private func ranked(_ apps: [AppUsage], by value: (AppUsage) -> (some Comparable)?) -> [AppUsage] {
        apps.compactMap { app in value(app).map { (app: app, value: $0) } }
            .sorted { lhs, rhs in
                if lhs.value != rhs.value { return lhs.value > rhs.value }
                return (lhs.app.name.lowercased(), lhs.app.id) < (rhs.app.name.lowercased(), rhs.app.id)
            }
            .map(\.app)
    }
}

private struct Baseline {
    let startTicks: UInt64
    let cpuTicks: UInt64
    let uptime: UInt64
}

private struct CachedIdentity {
    let startTicks: UInt64
    let executableUUID: UUID
    let identity: AppIdentity.Identity
}

private struct ScannedProcess {
    let pid: pid_t
    let counters: ProcessCounters
    let cpuPercent: Double?
}

private struct Scan {
    /// Awake seconds since the previous scan.
    let window: TimeInterval?
    var processes: [ScannedProcess] = []
    var deniedCount = 0
}

private struct Group {
    let identity: AppIdentity.Identity
    var processCount = 0
    var cpuPercent: Double?
    var memoryBytes: UInt64 = 0
}
