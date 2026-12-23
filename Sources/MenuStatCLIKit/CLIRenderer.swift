import ArgumentParser
import Foundation
import MenuStatCore

enum TopSort: String, CaseIterable, ExpressibleByArgument {
    case cpu
    case memory
    case impact
}

enum CLIRenderer {
    static func dashboard(
        snapshot: SystemSnapshot,
        interval: Double,
        width: Int = 80,
        useBars: Bool = false,
        useColor: Bool = false
    ) -> String {
        let ruler = String(repeating: "-", count: max(0, min(width, 110)))
        let gaugeWidth = min(12, max(6, width / 8))
        func gauge(_ fraction: Double?, color: GaugeColor?) -> String {
            guard useBars, let fraction, fraction.isFinite else { return "" }
            let filled = Int((min(1, max(0, fraction)) * Double(gaugeWidth)).rounded())
            let blocks = String(repeating: "█", count: filled) + String(repeating: "░", count: gaugeWidth - filled)
            if useColor, let color {
                return "\u{1B}[\(color.rawValue)m\(blocks)\u{1B}[0m  "
            }
            return blocks + "  "
        }

        let cpuLoad = snapshot.cpu.value?.total
        let gpuLoad = snapshot.gpu.value?.utilization
        let cpuGauge = gauge(cpuLoad, color: cpuLoad.map(GaugeColor.init(load:)))
        let memoryGauge = gauge(snapshot.memory.value?.usedPercent, color: snapshot.pressure.value.map(GaugeColor.init(pressure:)))
        let gpuGauge = gauge(gpuLoad, color: gpuLoad.map(GaugeColor.init(load:)))
        let fanGauge = gauge(snapshot.fans.value?.averageRangePercent, color: .cyan)
        let cpu = snapshot.cpu.displayValue { cpu in
            "\(cpu.total.percentString)  user \(cpu.user.percentString)  system \(cpu.system.percentString)  "
                + "busiest \(cpu.busiestCore?.percentString ?? "--")"
        }
        let memory = snapshot.memory.displayValue { memory in
            "\(memory.used.formattedBytes) / \(memory.total.formattedBytes)  "
                + "used \(memory.usedPercent.percentString)  available \(memory.available.formattedBytes)"
        }
        let pressure = snapshot.pressure.displayValue { "\($0.title) (\($0.level) of 3)" }
        return [
            "MenuStat \(snapshot.updatedAt.cliTimestamp)    refresh \(interval.cleanSeconds)s    press q to quit",
            ruler,
            "CPU      \(cpuGauge)\(cpu)",
            "Memory   \(memoryGauge)\(memory)",
            "GPU      \(gpuGauge)\(gpuSummary(snapshot.gpu))",
            "Pressure \(pressure)",
            "Fans     \(fanGauge)\(fanSummary(snapshot.fans))",
            "Uptime   \(snapshot.uptime.displayValue { $0.sinceBoot.uptimeDetailString })",
            "",
            top(snapshot: snapshot, sort: .impact, limit: 6)
        ].joined(separator: "\n")
    }

    static func allowsColor(environment: [String: String]) -> Bool {
        (environment["NO_COLOR"] ?? "").isEmpty && environment["TERM"] != "dumb"
    }

    static func plainSnapshot(snapshot: SystemSnapshot) -> String {
        let cpu = snapshot.cpu.displayValue { cpu in
            "\(cpu.total.percentString) total, \(cpu.user.percentString) user, "
                + "\(cpu.system.percentString) system, busiest core \(cpu.busiestCore?.percentString ?? "--")"
        }
        let memory = snapshot.memory.displayValue { memory in
            "\(memory.used.formattedBytes) used of \(memory.total.formattedBytes) "
                + "(\(memory.usedPercent.percentString)), \(memory.available.formattedBytes) available"
        }
        let pressure = snapshot.pressure.displayValue { "\($0.title) (\($0.level) of 3)" }
        let fans = fanSummary(snapshot.fans) + (snapshot.fans.unavailableReason.map { " (\($0))" } ?? "")
        return [
            "MenuStat snapshot \(snapshot.updatedAt.cliTimestamp)",
            "CPU: \(cpu)",
            "Memory: \(memory)",
            "GPU: \(gpuSummary(snapshot.gpu))",
            "Pressure: \(pressure)",
            "Fans: \(fans)",
            "Uptime: \(snapshot.uptime.displayValue { $0.sinceBoot.uptimeDetailString })",
            top(snapshot: snapshot, sort: .impact, limit: 5)
        ].joined(separator: "\n")
    }

    static func top(snapshot: SystemSnapshot, sort: TopSort, limit: Int) -> String {
        let apps = topApps(snapshot: snapshot, sort: sort, limit: limit)
        let title = sort == .impact ? "Top by CPU + memory" : "Top apps by \(sort.rawValue)"
        let rows = apps.enumerated().map { index, app in
            let printableName = app.name.filter { !$0.isNewline && ($0.asciiValue ?? 32) >= 32 }
            let name = printableName.truncated(to: 24).padding(toLength: 24, withPad: " ", startingAt: 0)
            let rank = "\(index + 1).".leftPadded(to: 3)
            return "\(rank) \(name)  "
                + "cpu \(app.cpuDisplay.leftPadded(to: 7))  "
                + "mem \(app.memoryBytes.formattedBytes.leftPadded(to: 9))  "
                + "score \(app.impactDisplay.leftPadded(to: 5))"
        }
        var lines = [title] + rows
        if rows.isEmpty {
            let status = snapshot.apps.displayValue { sort != .memory && $0.cpuWindow == nil ? "Warming up" : "No app usage yet." }
            lines.append("  \(status)")
        }
        if let visibility = snapshot.apps.value?.visibility {
            lines.append(visibility.disclosure)
        }
        return lines.joined(separator: "\n")
    }

    static func fans(_ sample: FanSample) -> String {
        var lines = [
            "Fans: \(sample.metric.displayValue(\.statusTitle))",
            "Source: \(sample.diagnostics.source)"
        ]
        if let reason = sample.metric.unavailableReason {
            lines.append("Detail: \(reason)")
        }
        for fan in sample.metric.value?.fans ?? [] {
            let minimum = fan.minimumRPM.map(String.init) ?? "--"
            let maximum = fan.maximumRPM.map(String.init) ?? "--"
            let range = fan.rangePercent?.percentString ?? "--"
            lines.append("Fan \(fan.index): \(fan.rpm) RPM (\(fan.activity.title)), min \(minimum), max \(maximum), range \(range)")
        }
        return lines.joined(separator: "\n")
    }

    static func topApps(snapshot: SystemSnapshot, sort: TopSort, limit: Int) -> [AppUsage] {
        let apps = switch sort {
        case .cpu: snapshot.apps.value?.topCPU
        case .memory: snapshot.apps.value?.topMemory
        case .impact: snapshot.apps.value?.topImpact
        }
        return Array((apps ?? []).prefix(max(0, limit)))
    }

    private static func gpuSummary(_ gpu: Metric<GPUSnapshot>) -> String {
        gpu.displayValue { gpu in
            "\(gpu.utilization?.percentString ?? "--") device, renderer \(gpu.rendererUtilization?.percentString ?? "--"), "
                + "tiler \(gpu.tilerUtilization?.percentString ?? "--"), memory \(gpu.memoryBytes?.formattedBytes ?? "--")"
        }
    }

    private static func fanSummary(_ fans: Metric<FanSnapshot>) -> String {
        fans.displayValue { "\($0.statusTitle), \($0.rpmText), range \($0.rangeText)" }
    }
}

private enum GaugeColor: Int {
    case red = 31
    case green = 32
    case amber = 33
    case cyan = 36

    init(load: Double) {
        switch load {
        case ..<0.60: self = .green
        case ..<0.85: self = .amber
        default: self = .red
        }
    }

    init(pressure: MemoryPressure) {
        self = switch pressure {
        case .normal: .green
        case .warning: .amber
        case .critical: .red
        }
    }
}

private extension Date {
    var cliTimestamp: String {
        formatted(.iso8601)
    }
}

private extension String {
    func truncated(to length: Int) -> String {
        guard count > length else { return self }
        guard length > 3 else { return String(prefix(length)) }
        return String(prefix(length - 3)) + "..."
    }

    func leftPadded(to length: Int) -> String {
        guard count < length else { return self }
        return String(repeating: " ", count: length - count) + self
    }
}

extension Double {
    var cleanSeconds: String {
        String(format: "%g", self)
    }
}
