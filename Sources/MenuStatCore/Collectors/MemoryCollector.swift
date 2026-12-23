/// Physical memory use and the kernel memory pressure level.
final class MemoryCollector {
    private let host: any HostStatisticsProviding
    private let sysctl: any SysctlReading
    private let time: any TimeSource
    private let totalMemory: UInt64

    init(host: any HostStatisticsProviding, sysctl: any SysctlReading, time: any TimeSource, totalMemory: UInt64) {
        self.host = host
        self.sysctl = sysctl
        self.time = time
        self.totalMemory = totalMemory
    }

    func sample() -> Metric<MemorySnapshot> {
        do throws(TelemetryError) {
            let pageSize = try host.pageSize()
            let pages = try host.vmCounters()
            let snapshot = MemorySnapshot(
                total: totalMemory,
                appMemory: saturatingDifference(pages.internal, pages.purgeable) * pageSize,
                wired: pages.wired * pageSize,
                compressed: pages.compressor * pageSize,
                cachedFiles: (pages.external + pages.purgeable) * pageSize,
                // `free_count` includes the speculative pages, and so does `external`.
                free: saturatingDifference(pages.free, pages.speculative) * pageSize,
                active: pages.active * pageSize,
                inactive: pages.inactive * pageSize,
                speculative: pages.speculative * pageSize,
                purgeable: pages.purgeable * pageSize,
                pageSize: pageSize,
                swap: sysctl.swapUsage()
            )
            return Metric(.available(snapshot), updatedAt: time.wallDate())
        } catch {
            return Metric(.unavailable(reason: error.reason), updatedAt: time.wallDate())
        }
    }

    func samplePressure() -> Metric<MemoryPressure> {
        let state: MetricState<MemoryPressure> = if let level = sysctl.integer("kern.memorystatus_vm_pressure_level") {
            if let pressure = MemoryPressure(rawValue: Int(level)) {
                .available(pressure)
            } else {
                .unavailable(reason: "Unrecognized kernel pressure level \(level)")
            }
        } else {
            .unavailable(reason: "Unable to read kernel memory pressure")
        }
        return Metric(state, updatedAt: time.wallDate())
    }

    private func saturatingDifference(_ lhs: UInt64, _ rhs: UInt64) -> UInt64 {
        lhs > rhs ? lhs - rhs : 0
    }
}
