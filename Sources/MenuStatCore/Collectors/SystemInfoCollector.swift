import Foundation

/// Fixed chip facts, read once, and uptime.
struct SystemInfoCollector {
    let chip: ChipInfo
    private let sysctl: any SysctlReading
    private let time: any TimeSource

    init(sysctl: any SysctlReading, clusters: any CoreClusterReading, time: any TimeSource) {
        self.sysctl = sysctl
        self.time = time
        let logicalCoreCount = sysctl.integer("hw.logicalcpu").map { Int($0) } ?? ProcessInfo.processInfo.processorCount
        chip = ChipInfo(
            name: sysctl.string("machdep.cpu.brand_string"),
            logicalCoreCount: logicalCoreCount,
            coreTypes: Self.coreTypes(count: logicalCoreCount, sysctl: sysctl, clusters: clusters.clusters())
        )
    }

    func sampleUptime() -> Metric<UptimeSnapshot> {
        let now = time.wallDate()
        guard let bootDate = sysctl.bootDate() else {
            return Metric(.unavailable(reason: "Unable to read the boot time"), updatedAt: now)
        }
        let uptime = UptimeSnapshot(
            sinceBoot: max(0, now.timeIntervalSince(bootDate)),
            awake: Double(time.uptimeNanoseconds()) / 1_000_000_000
        )
        return Metric(.available(uptime), updatedAt: now)
    }

    /// One type per logical core, or empty if no source accounts for every core.
    private static func coreTypes(count: Int, sysctl: any SysctlReading, clusters: [CoreCluster]) -> [CPUCoreType] {
        if clusters.count == count {
            return clusters.sorted { $0.logicalID < $1.logicalID }.map { cluster in
                switch cluster.clusterType {
                case "P": .performance
                case "E": .efficiency
                default: .unknown
                }
            }
        }

        // Logical core numbers start in the highest perf level: Efficiency (1) comes before Performance (0).
        var types: [CPUCoreType] = []
        let levelCount = Int(sysctl.integer("hw.nperflevels") ?? 0)
        for level in stride(from: levelCount - 1, through: 0, by: -1) {
            guard let cores = sysctl.integer("hw.perflevel\(level).logicalcpu"), cores > 0 else { return [] }
            let type: CPUCoreType = switch sysctl.string("hw.perflevel\(level).name") {
            case "Performance": .performance
            case "Efficiency": .efficiency
            default: .unknown
            }
            types.append(contentsOf: repeatElement(type, count: Int(cores)))
        }
        return types.count == count ? types : []
    }
}
