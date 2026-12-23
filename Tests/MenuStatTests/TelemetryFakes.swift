import Darwin
import Foundation
@testable import MenuStatCore

/// Deterministic doubles for the telemetry seams. No fake reads the machine or the clock.
final class FakeTimeSource: TimeSource {
    /// Apple Silicon default: 1 tick = 125/3 ns.
    var timebase = MachTimebase(numer: 125, denom: 3)
    var uptime: UInt64 = 1_000_000_000_000
    var wall = Date(timeIntervalSince1970: 1_800_000_000)

    func uptimeNanoseconds() -> UInt64 { uptime }
    func wallDate() -> Date { wall }

    /// Moves both clocks. To model sleep, change only `wall`.
    func advance(seconds: TimeInterval) {
        uptime += UInt64(seconds * 1_000_000_000)
        wall += seconds
    }
}

final class FakeHost: HostStatisticsProviding {
    var ticks: Result<[CoreTicks], TelemetryError> = .success([])
    var counters: Result<VMCounters, TelemetryError> = .success(VMCounters())
    var bytesPerPage: Result<UInt64, TelemetryError> = .success(16384)
    /// Runs before each tick read, for example to record the sampling order.
    var onCoreTicks: (() -> Void)?

    func coreTicks() throws(TelemetryError) -> [CoreTicks] {
        onCoreTicks?()
        return try ticks.get()
    }

    func vmCounters() throws(TelemetryError) -> VMCounters { try counters.get() }
    func pageSize() throws(TelemetryError) -> UInt64 { try bytesPerPage.get() }
}

/// A missing key is a failed read.
final class FakeSysctl: SysctlReading {
    var integers: [String: Int64] = [:]
    var strings: [String: String] = [:]
    var swap: SwapUsage?
    var boot: Date?

    func integer(_ name: String) -> Int64? { integers[name] }
    func string(_ name: String) -> String? { strings[name] }
    func swapUsage() -> SwapUsage? { swap }
    func bootDate() -> Date? { boot }
}

struct FakeProcess {
    var result: ProcessReadResult
    var path: String?
    var name: String?

    static func running(
        cpuTicks: UInt64 = 0,
        footprint: UInt64 = 0,
        startTicks: UInt64 = 1,
        uuid: UUID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1)),
        path: String? = nil,
        name: String? = nil
    ) -> FakeProcess {
        let counters = ProcessCounters(startTicks: startTicks, executableUUID: uuid, cpuTicks: cpuTicks, footprintBytes: footprint)
        return FakeProcess(result: .counters(counters), path: path, name: name)
    }
}

final class FakeProcesses: ProcessInspecting {
    var processes: [pid_t: FakeProcess] = [:]
    var listError: TelemetryError?
    /// Runs before each read, for example to advance a `FakeTimeSource` during a scan.
    var onRead: ((pid_t) -> Void)?
    private(set) var pathLookups: [pid_t] = []

    /// Ascending, so scan order is stable.
    func processIDs() throws(TelemetryError) -> [pid_t] {
        if let listError { throw listError }
        return processes.keys.sorted()
    }

    func read(_ pid: pid_t) -> ProcessReadResult {
        onRead?(pid)
        return processes[pid]?.result ?? .exited
    }

    func executablePath(_ pid: pid_t) -> String? {
        pathLookups.append(pid)
        return processes[pid]?.path
    }

    func processName(_ pid: pid_t) -> String? { processes[pid]?.name }
}

final class FakeClusters: CoreClusterReading {
    var entries: [CoreCluster] = []

    func clusters() -> [CoreCluster] { entries }
}
