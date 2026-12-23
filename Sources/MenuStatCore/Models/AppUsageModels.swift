import Foundation

public enum ProcessVisibilityScope: String, Sendable {
    case allProcesses
    /// The kernel denied some processes. Without root, these belong to other users and to the system.
    case currentUser
}

public struct ProcessVisibility: Sendable, Equatable {
    public let accessibleProcessCount: Int
    public let inaccessibleProcessCount: Int

    public init(accessibleProcessCount: Int, inaccessibleProcessCount: Int) {
        self.accessibleProcessCount = accessibleProcessCount
        self.inaccessibleProcessCount = inaccessibleProcessCount
    }

    public var totalProcessCount: Int { accessibleProcessCount + inaccessibleProcessCount }
    public var scope: ProcessVisibilityScope { inaccessibleProcessCount == 0 ? .allProcesses : .currentUser }
}

public struct AppUsage: Identifiable, Sendable, Equatable {
    /// Stable identity: `app:<bundle path>`, `exec:<executable path>`, `name:<process name>` or `pid:<pid>`.
    public let id: String
    public let name: String
    public let path: String?
    public let processCount: Int
    /// 100 = one fully used core. `nil` if no process in the group has a CPU baseline.
    public let cpuPercent: Double?
    /// Sum of physical footprints.
    public let memoryBytes: UInt64
    /// `cpuPercent + 0.35 * memory share in percent`. A sort key, not a thermal, GPU or energy measurement.
    public let impactScore: Double?

    public init(
        id: String, name: String, path: String?, processCount: Int, cpuPercent: Double?, memoryBytes: UInt64, impactScore: Double?
    ) {
        self.id = id
        self.name = name
        self.path = path
        self.processCount = processCount
        self.cpuPercent = cpuPercent
        self.memoryBytes = memoryBytes
        self.impactScore = impactScore
    }
}

/// Complete rankings. Callers apply their own limits.
public struct AppUsageSnapshot: Sendable, Equatable {
    /// Only groups with a measured CPU value.
    public let topCPU: [AppUsage]
    public let topMemory: [AppUsage]
    /// Only groups with a measured CPU value.
    public let topImpact: [AppUsage]
    public let visibility: ProcessVisibility
    /// Length of the CPU measurement in awake seconds. `nil` if there is no baseline yet, so memory data only.
    public let cpuWindow: TimeInterval?

    public init(
        topCPU: [AppUsage], topMemory: [AppUsage], topImpact: [AppUsage], visibility: ProcessVisibility, cpuWindow: TimeInterval?
    ) {
        self.topCPU = topCPU
        self.topMemory = topMemory
        self.topImpact = topImpact
        self.visibility = visibility
        self.cpuWindow = cpuWindow
    }
}
