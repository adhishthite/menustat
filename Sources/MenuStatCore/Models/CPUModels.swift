public enum CPUCoreType: String, Sendable {
    case performance
    case efficiency
    case unknown
}

/// Fractions (0...1) of all logical-core ticks between two samples. `total` = 1 - `idle`.
public struct CPUSnapshot: Sendable, Equatable {
    public let total: Double
    public let user: Double
    public let system: Double
    public let idle: Double
    public let nice: Double
    /// One entry per logical core, in `host_processor_info` slot order.
    public let perCore: [Double]
    /// Same order and count as `perCore`, or empty if the topology is unknown.
    public let coreTypes: [CPUCoreType]

    public init(total: Double, user: Double, system: Double, idle: Double, nice: Double, perCore: [Double], coreTypes: [CPUCoreType] = []) {
        self.total = total
        self.user = user
        self.system = system
        self.idle = idle
        self.nice = nice
        self.perCore = perCore
        self.coreTypes = coreTypes
    }

    public var busiestCore: Double? { perCore.max() }
}
