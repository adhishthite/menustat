public struct SwapUsage: Sendable, Equatable {
    public let used: UInt64
    public let total: UInt64

    public init(used: UInt64, total: UInt64) {
        self.used = used
        self.total = total
    }
}

/// Physical memory in bytes. `appMemory`, `wired`, `compressed`, `cachedFiles` and `free` do not overlap.
public struct MemorySnapshot: Sendable, Equatable {
    public let total: UInt64
    /// `internal - purgeable`
    public let appMemory: UInt64
    public let wired: UInt64
    public let compressed: UInt64
    /// `external + purgeable`. Includes speculative pages, which are file-backed.
    public let cachedFiles: UInt64
    /// `free_count - speculative_count`, the value that `vm_stat` prints as "Pages free".
    public let free: UInt64
    public let active: UInt64
    public let inactive: UInt64
    public let speculative: UInt64
    public let purgeable: UInt64
    public let pageSize: UInt64
    /// `nil` if `vm.swapusage` could not be read.
    public let swap: SwapUsage?

    public init(
        total: UInt64, appMemory: UInt64, wired: UInt64, compressed: UInt64, cachedFiles: UInt64, free: UInt64,
        active: UInt64, inactive: UInt64, speculative: UInt64, purgeable: UInt64, pageSize: UInt64, swap: SwapUsage?
    ) {
        self.total = total
        self.appMemory = appMemory
        self.wired = wired
        self.compressed = compressed
        self.cachedFiles = cachedFiles
        self.free = free
        self.active = active
        self.inactive = inactive
        self.speculative = speculative
        self.purgeable = purgeable
        self.pageSize = pageSize
        self.swap = swap
    }

    public var used: UInt64 { min(total, appMemory + wired + compressed) }
    public var available: UInt64 { min(total, free + cachedFiles) }
    public var usedPercent: Double { total > 0 ? Double(used) / Double(total) : 0 }
    public var availablePercent: Double { total > 0 ? Double(available) / Double(total) : 0 }
}

/// The kernel level from `kern.memorystatus_vm_pressure_level`. Raw values equal `DISPATCH_MEMORYPRESSURE_*`.
public enum MemoryPressure: Int, Sendable, CaseIterable {
    case normal = 1
    case warning = 2
    case critical = 4
}
