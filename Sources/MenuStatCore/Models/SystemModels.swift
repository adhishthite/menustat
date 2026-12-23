import Foundation

public struct ChipInfo: Sendable, Equatable {
    public let name: String?
    public let logicalCoreCount: Int
    /// In logical-core order, or empty if unknown.
    public let coreTypes: [CPUCoreType]

    public init(name: String?, logicalCoreCount: Int, coreTypes: [CPUCoreType]) {
        self.name = name
        self.logicalCoreCount = logicalCoreCount
        self.coreTypes = coreTypes
    }
}

public struct UptimeSnapshot: Sendable, Equatable {
    /// Wall-clock time since `kern.boottime`, sleep included.
    public let sinceBoot: TimeInterval
    /// Time awake since boot, sleep excluded.
    public let awake: TimeInterval

    public init(sinceBoot: TimeInterval, awake: TimeInterval) {
        self.sinceBoot = sinceBoot
        self.awake = awake
    }
}

public struct SystemSnapshot: Sendable {
    public let chip: ChipInfo
    public let cpu: Metric<CPUSnapshot>
    public let memory: Metric<MemorySnapshot>
    public let pressure: Metric<MemoryPressure>
    public let gpu: Metric<GPUSnapshot>
    public let fans: Metric<FanSnapshot>
    public let fanDiagnostics: FanDiagnostics
    /// Can be older than the other metrics. Check its `updatedAt`.
    public let apps: Metric<AppUsageSnapshot>
    public let uptime: Metric<UptimeSnapshot>
    /// When this snapshot was assembled. This is not the age of each metric.
    public let updatedAt: Date

    public init(
        chip: ChipInfo, cpu: Metric<CPUSnapshot>, memory: Metric<MemorySnapshot>, pressure: Metric<MemoryPressure>,
        gpu: Metric<GPUSnapshot>, fans: Metric<FanSnapshot>, fanDiagnostics: FanDiagnostics,
        apps: Metric<AppUsageSnapshot>, uptime: Metric<UptimeSnapshot>, updatedAt: Date
    ) {
        self.chip = chip
        self.cpu = cpu
        self.memory = memory
        self.pressure = pressure
        self.gpu = gpu
        self.fans = fans
        self.fanDiagnostics = fanDiagnostics
        self.apps = apps
        self.uptime = uptime
        self.updatedAt = updatedAt
    }

    /// Placeholder before the first sample. Every metric is `.notSampled`.
    public static let empty = SystemSnapshot(
        chip: ChipInfo(name: nil, logicalCoreCount: ProcessInfo.processInfo.processorCount, coreTypes: []),
        cpu: .notSampled, memory: .notSampled, pressure: .notSampled, gpu: .notSampled, fans: .notSampled,
        fanDiagnostics: .none, apps: .notSampled, uptime: .notSampled, updatedAt: Date()
    )
}
