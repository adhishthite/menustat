import Foundation
import MenuStatCore

// What the panel, the menu and the menu bar say about each metric. All three use the same words and colors.

private let missing = "--"

extension MetricKind {
    var accent: ThemeColor {
        switch self {
        case .cpu: Theme.cpu
        case .memory: Theme.memory
        case .gpu: Theme.gpu
        case .pressure: Theme.pressure
        case .fans: Theme.fan
        }
    }

    /// Pressure takes its color from the kernel level, and is neutral while the level is unknown.
    func tint(_ snapshot: SystemSnapshot) -> ThemeColor {
        guard self == .pressure else { return accent }
        return snapshot.pressure.value?.tint ?? Theme.textSecondary
    }

    func isWarming(_ snapshot: SystemSnapshot) -> Bool {
        switch self {
        case .cpu: snapshot.cpu.isWarming
        case .memory: snapshot.memory.isWarming
        case .gpu: snapshot.gpu.isWarming
        case .pressure: snapshot.pressure.isWarming
        case .fans: snapshot.fans.isWarming
        }
    }

    func tileValue(_ snapshot: SystemSnapshot) -> String {
        switch self {
        case .cpu: snapshot.cpu.value?.total.percentString ?? missing
        case .memory: snapshot.memory.value?.usedPercent.percentString ?? missing
        case .gpu: snapshot.gpu.value?.utilization?.percentString ?? missing
        case .pressure: snapshot.pressure.value?.title ?? missing
        case .fans: snapshot.fans.value?.fastestRPM.formatted() ?? missing
        }
    }

    func progress(_ snapshot: SystemSnapshot) -> Double? {
        switch self {
        case .cpu: snapshot.cpu.value?.total
        case .memory: snapshot.memory.value?.usedPercent
        case .gpu: snapshot.gpu.value?.utilization
        case .pressure: snapshot.pressure.value.map { Double($0.level) / 3 }
        // The same fan as the value.
        case .fans: snapshot.fans.value?.fastest?.rangePercent
        }
    }

    @MainActor
    func tileCaption(_ snapshot: SystemSnapshot) -> String {
        if isWarming(snapshot) { return "Warming up" }
        let caption: String? = switch self {
        case .cpu: snapshot.cpu.value.map { _ in "\(snapshot.chip.logicalCoreCount) cores" }
        case .memory: snapshot.memory.value?.used.formattedBytesShort
        case .gpu: snapshot.gpu.value.map { gpu in gpu.coreCount.map { "\($0) cores" } ?? "AGX" }
        case .pressure: snapshot.pressure.value.map { "Level \($0.level) of 3" }
        case .fans: snapshot.fans.value.map { "RPM · \($0.statusTitle)" }
        }
        if let caption { return caption }
        return self == .fans && snapshot.hasNoFans ? "No fans" : "Unavailable"
    }

    /// One row of the status menu. `Sampling…` until a fresh reading exists.
    func menuRow(_ snapshot: SystemSnapshot) -> String {
        if isWarming(snapshot) { return "\(title): Sampling…" }
        let value = switch self {
        case .fans: snapshot.fans.value.map { $0.isMoving ? "\($0.fastestRPM.formatted()) RPM" : "Off" }
            ?? (snapshot.hasNoFans ? "None" : "Unavailable")
        default: tileValue(snapshot)
        }
        return "\(title): \(value)"
    }

    var help: String {
        switch self {
        case .cpu: "Total CPU load across all cores"
        case .memory: "Unified memory in use"
        case .gpu: "Apple GPU utilization"
        case .pressure: "macOS memory pressure"
        case .fans: "Speed of the fastest fan"
        }
    }
}

extension SystemSnapshot {
    /// SMC answered that this Mac has no fans, as on a MacBook Air.
    var hasNoFans: Bool {
        fans.unavailableReason != nil && fanDiagnostics.reportedFanCount == 0
    }
}

extension FanSnapshot {
    var fastest: FanReading? {
        fans.max { $0.rpm < $1.rpm }
    }

    var fastestRPM: Int {
        fastest?.rpm ?? 0
    }
}

extension MemoryPressure {
    var tint: ThemeColor {
        switch self {
        case .normal: Theme.memory
        case .warning: Theme.pressure
        case .critical: Theme.critical
        }
    }

    /// For the menu bar, where space is tight.
    var compactTitle: String {
        switch self {
        case .normal: "OK"
        case .warning: "WARN"
        case .critical: "CRIT"
        }
    }

    var helpText: String {
        switch self {
        case .normal: "Normal: macOS has enough memory without aggressive reclaiming."
        case .warning: "Warning: macOS is working harder to reclaim or compress memory."
        case .critical: "Critical: apps can slow down while macOS compresses or swaps."
        }
    }
}

@MainActor
extension UInt64 {
    var formattedBytesShort: String {
        ByteFormatters.shortBytes.string(fromByteCount: Int64(clamping: self))
    }
}

@MainActor
private enum ByteFormatters {
    static let shortBytes: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .memory
        formatter.allowedUnits = [.useGB, .useMB, .useKB]
        formatter.zeroPadsFractionDigits = false
        formatter.allowsNonnumericFormatting = false
        return formatter
    }()
}

extension Metric where Value == AppUsageSnapshot {
    /// The "Top CPU Apps" rows of the status menu, or one row that says why there are none.
    func menuRows(limit: Int) -> [String] {
        if let apps = value, apps.cpuWindow != nil {
            let rows = apps.topCPU.prefix(limit).map { "\($0.name)  \($0.cpuLabel)" }
            return rows.isEmpty ? ["No app usage yet."] : rows
        }
        return [unavailableReason == nil ? "Sampling…" : "Unavailable"]
    }
}

extension AppUsage {
    /// Like `cpuDisplay`, but a load above zero never reads as zero.
    var cpuLabel: String {
        guard let cpuPercent, cpuPercent > 0, cpuDisplay == 0.0.percentString else { return cpuDisplay }
        return "<\(0.01.percentString)"
    }
}
