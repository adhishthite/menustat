import Foundation

/// Not `Sendable`. One serial owner calls it, for example `TelemetryActor`.
public final class SystemSampler {
    public let chip: ChipInfo
    private let info: SystemInfoCollector
    private let cpu: CPUCollector
    private let memory: MemoryCollector
    private let processes: ProcessUsageCollector
    private let gpu: GPUCollector
    private let fans: FanCollector
    private let time: any TimeSource

    // The last value of each metric that `sample(_:)` read. Skipped metrics keep theirs.
    private var latestCPU: Metric<CPUSnapshot> = .notSampled
    private var latestMemory: Metric<MemorySnapshot> = .notSampled
    private var latestPressure: Metric<MemoryPressure> = .notSampled
    private var latestGPU: Metric<GPUSnapshot> = .notSampled
    private var latestFans = FanSample(metric: .notSampled, diagnostics: .none)
    private var latestUptime: Metric<UptimeSnapshot> = .notSampled

    public convenience init() {
        self.init(
            time: LiveTimeSource(), host: LiveHostStatistics(), sysctl: LiveSysctl(), clusters: LiveCoreClusters(),
            processes: LiveProcessInspector(), gpu: LiveGPURegistry(), smc: LiveSMCTransport(),
            totalMemory: ProcessInfo.processInfo.physicalMemory
        )
    }

    init(
        time: any TimeSource, host: any HostStatisticsProviding, sysctl: any SysctlReading, clusters: any CoreClusterReading,
        processes: any ProcessInspecting, gpu: any GPURegistryReading, smc: any SMCTransport, totalMemory: UInt64
    ) {
        self.time = time
        info = SystemInfoCollector(sysctl: sysctl, clusters: clusters, time: time)
        chip = info.chip
        cpu = CPUCollector(host: host, time: time, coreTypes: info.chip.coreTypes)
        memory = MemoryCollector(host: host, sysctl: sysctl, time: time, totalMemory: totalMemory)
        self.processes = ProcessUsageCollector(inspector: processes, time: time, totalMemory: totalMemory)
        self.gpu = GPUCollector(registry: gpu, time: time)
        fans = FanCollector(transport: smc, time: time)
    }

    public func sampleCPU() -> Metric<CPUSnapshot> { cpu.sample() }
    public func sampleMemory() -> Metric<MemorySnapshot> { memory.sample() }
    public func samplePressure() -> Metric<MemoryPressure> { memory.samplePressure() }
    public func sampleGPU() -> Metric<GPUSnapshot> { gpu.sample() }
    public func sampleFans() -> FanSample { fans.sample() }
    public func sampleAppUsage() -> Metric<AppUsageSnapshot> { processes.sample() }
    public func sampleUptime() -> Metric<UptimeSnapshot> { info.sampleUptime() }

    /// Records new CPU and process baselines, as requested. The next `sample` measures from here.
    public func prime(_ subsystems: TelemetrySubsystems = .deltaBased) {
        // A failed read must leave no baseline, not an old one.
        if subsystems.contains(.cpu) {
            cpu.discardBaseline()
            _ = cpu.sample()
        }
        if subsystems.contains(.apps) {
            processes.discardBaseline()
            processes.prime()
        }
    }

    /// Reads only the requested subsystems. The others keep their last value and date.
    /// A skipped delta subsystem loses its baseline, so it never averages over the time it was not sampled.
    public func sample(_ subsystems: TelemetrySubsystems = .all) -> SystemSnapshot {
        // CPU first, so the work of this sample does not count as load.
        if subsystems.contains(.cpu) {
            latestCPU = sampleCPU()
        } else {
            cpu.discardBaseline()
        }
        if subsystems.contains(.memory) { latestMemory = sampleMemory() }
        if subsystems.contains(.pressure) { latestPressure = samplePressure() }
        if subsystems.contains(.gpu) { latestGPU = sampleGPU() }
        if subsystems.contains(.fans) { latestFans = sampleFans() }
        if subsystems.contains(.uptime) { latestUptime = sampleUptime() }
        // Apps last, because the process scan is the most work.
        if subsystems.contains(.apps) {
            _ = sampleAppUsage()
        } else {
            processes.discardBaseline()
        }
        return SystemSnapshot(
            chip: chip, cpu: latestCPU, memory: latestMemory, pressure: latestPressure, gpu: latestGPU,
            fans: latestFans.metric, fanDiagnostics: latestFans.diagnostics, apps: processes.latest, uptime: latestUptime,
            updatedAt: time.wallDate()
        )
    }
}
