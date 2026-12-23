import Foundation
import MenuStatCore
@testable import MenuStatApp

enum TestSnapshots {
    static let updatedAt = Date(timeIntervalSince1970: 1_700_000_000)
    static let cpu = CPUSnapshot(
        total: 0.42, user: 0.30, system: 0.12, idle: 0.58, nice: 0,
        perCore: [0.10, 0.78, 0.32, 0.12, 0.05, 0.08, 0.14, 0.18],
        coreTypes: [.performance, .performance, .performance, .performance, .efficiency, .efficiency, .efficiency, .efficiency]
    )
    static let memory = MemorySnapshot(
        total: 16_000_000_000, appMemory: 6_600_000_000, wired: 2_000_000_000, compressed: 1_000_000_000,
        cachedFiles: 5_400_000_000, free: 1_000_000_000, active: 5_000_000_000, inactive: 3_000_000_000, speculative: 2_400_000_000,
        purgeable: 0, pageSize: 16384, swap: SwapUsage(used: 50_000_000, total: 100_000_000)
    )
    static let gpu = GPUSnapshot(
        utilization: 0.31, rendererUtilization: 0.22, tilerUtilization: 0.18,
        memoryBytes: 2_048_000_000, coreCount: 14, model: "Apple Test GPU"
    )
    static let fans = FanSnapshot(fans: [
        FanReading(index: 1, rpm: 3200, minimumRPM: 1200, maximumRPM: 5200)
    ])
    static let diagnostics = FanDiagnostics(source: "test", attemptedKeys: ["FNum", "F0Ac", "F1Ac"], reportedFanCount: 2)

    static func cpu(performance: Int, efficiency: Int) -> CPUSnapshot {
        let count = performance + efficiency
        return CPUSnapshot(
            total: 0.42, user: 0.30, system: 0.12, idle: 0.58, nice: 0,
            perCore: (0..<count).map { Double(($0 * 17) % 101) / 100 },
            coreTypes: (0..<count).map { $0 < efficiency ? .efficiency : .performance }
        )
    }

    /// Five minutes of five-second samples that end at `updatedAt`.
    static func histories() -> MetricHistories {
        func points(_ base: Double, _ swing: Double) -> [MetricPoint] {
            (0..<60).map { index in
                MetricPoint(
                    date: updatedAt + TimeInterval((index - 59) * 5),
                    value: base + swing * sin(Double(index) / 5) + swing / 3 * sin(Double(index) / 1.7)
                )
            }
        }
        return MetricHistories(cpu: points(0.40, 0.18), memory: points(0.60, 0.04), gpu: points(0.30, 0.14))
    }

    /// Realistic readings for the documentation screenshots.
    static func showcase() -> SystemSnapshot {
        func app(_ name: String, _ path: String, cpu: Double, megabytes: UInt64) -> AppUsage {
            AppUsage(
                id: path, name: name, path: path, processCount: 1, cpuPercent: cpu,
                memoryBytes: megabytes * 1_000_000, impactScore: cpu
            )
        }
        let apps = [
            app("Xcode", "/Applications/Xcode.app", cpu: 86.4, megabytes: 2900),
            app("node", "/opt/homebrew/bin/node", cpu: 41.2, megabytes: 640),
            app("Safari", "/Applications/Safari.app", cpu: 23.7, megabytes: 1800),
            app("node", "/usr/local/bin/node", cpu: 12.1, megabytes: 310),
            app("Terminal", "/System/Applications/Utilities/Terminal.app", cpu: 6.8, megabytes: 190),
            app("Music", "/System/Applications/Music.app", cpu: 2.3, megabytes: 260),
            app("Notes", "/System/Applications/Notes.app", cpu: 0.6, megabytes: 220),
            app("Calendar", "/System/Applications/Calendar.app", cpu: 0.2, megabytes: 140)
        ]
        let usage = AppUsageSnapshot(
            topCPU: apps, topMemory: apps.sorted { $0.memoryBytes > $1.memoryBytes }, topImpact: apps,
            visibility: ProcessVisibility(accessibleProcessCount: 512, inaccessibleProcessCount: 301), cpuWindow: 5
        )
        let cpu = cpu(performance: 8, efficiency: 2)
        return SystemSnapshot(
            chip: ChipInfo(name: "Apple M1 Pro", logicalCoreCount: cpu.perCore.count, coreTypes: cpu.coreTypes),
            cpu: available(cpu), memory: available(memory), pressure: available(.normal), gpu: available(gpu),
            fans: available(fans), fanDiagnostics: diagnostics, apps: available(usage),
            uptime: available(UptimeSnapshot(sinceBoot: 357_000, awake: 100_000)), updatedAt: updatedAt
        )
    }

    static func available<Value>(_ value: Value) -> Metric<Value> {
        Metric(.available(value), updatedAt: updatedAt)
    }

    static func system(
        cpu: Metric<CPUSnapshot> = available(cpu), memory: Metric<MemorySnapshot> = available(memory),
        gpu: Metric<GPUSnapshot> = available(gpu), pressure: Metric<MemoryPressure> = available(.normal),
        fans: Metric<FanSnapshot> = available(fans), apps: Metric<AppUsageSnapshot> = available(appUsage(count: 12))
    ) -> SystemSnapshot {
        SystemSnapshot(
            chip: ChipInfo(name: "Apple Test", logicalCoreCount: Self.cpu.perCore.count, coreTypes: Self.cpu.coreTypes),
            cpu: cpu, memory: memory, pressure: pressure, gpu: gpu, fans: fans, fanDiagnostics: diagnostics, apps: apps,
            uptime: available(UptimeSnapshot(sinceBoot: 3661, awake: 3600)), updatedAt: updatedAt
        )
    }

    static func appUsage(count: Int, cpuWindow: TimeInterval? = 0.25) -> AppUsageSnapshot {
        let apps = (0..<count).map { index in
            let name = "Very Long Developer App Name \(index) Helper Renderer Worker"
            return AppUsage(
                id: "app:\(index)", name: name, path: "/Applications/Example \(index).app", processCount: 2,
                cpuPercent: cpuWindow == nil ? nil : Double(count - index) * 2.7, memoryBytes: UInt64(index + 1) * 512 * 1024 * 1024,
                impactScore: cpuWindow == nil ? nil : Double(count - index) * 5
            )
        }
        let cpuRanking = cpuWindow == nil ? [] : apps
        return AppUsageSnapshot(
            topCPU: cpuRanking, topMemory: Array(apps.reversed()), topImpact: cpuRanking,
            visibility: ProcessVisibility(accessibleProcessCount: count * 2, inaccessibleProcessCount: 3), cpuWindow: cpuWindow
        )
    }
}
