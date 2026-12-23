import MenuStatCore
import SwiftUI

/// The recent readings behind the sparklines, oldest first.
struct MetricHistories: Equatable {
    var cpu: [MetricPoint] = []
    var memory: [MetricPoint] = []
    var gpu: [MetricPoint] = []
}

/// The cards below the metric strip for one section.
struct DetailView: View {
    let section: MetricKind
    let snapshot: SystemSnapshot
    let histories: MetricHistories
    let topAppRows: Int

    var body: some View {
        VStack(spacing: 10) {
            switch section {
            case .cpu:
                CPUDetail(snapshot: snapshot, run: run(histories.cpu), topAppRows: topAppRows)
            case .memory:
                MemoryDetail(snapshot: snapshot, run: run(histories.memory), topAppRows: topAppRows)
            case .gpu:
                GPUDetail(snapshot: snapshot, run: run(histories.gpu), topAppRows: topAppRows)
            case .pressure:
                PressureDetail(snapshot: snapshot, topAppRows: topAppRows)
            case .fans:
                FanDetail(snapshot: snapshot, topAppRows: topAppRows)
            }
        }
    }

    private func run(_ points: [MetricPoint]) -> [MetricPoint] {
        Trend.trailingRun(points, asOf: snapshot.updatedAt)
    }
}

private struct CPUDetail: View {
    let snapshot: SystemSnapshot
    let run: [MetricPoint]
    let topAppRows: Int

    var body: some View {
        let cpu = snapshot.cpu.value
        HeroCard(
            title: "CPU load",
            value: MetricKind.cpu.tileValue(snapshot),
            detail: snapshot.cpu.unavailableReason,
            tint: Theme.cpu,
            run: run
        )
        StatGrid(stats: [
            Stat(
                label: "User",
                value: cpu?.user.percentString ?? "--",
                help: "Time in app code. Low-priority (nice) work: \(cpu?.nice.percentString ?? "--")."
            ),
            Stat(label: "System", value: cpu?.system.percentString ?? "--", help: "Time in the macOS kernel."),
            Stat(label: "Idle", value: cpu?.idle.percentString ?? "--", help: "Capacity that was not used."),
            Stat(label: "Busiest core", value: cpu?.busiestCore?.percentString ?? "--", help: "The highest load on one logical core.")
        ])
        if let cpu, !cpu.perCore.isEmpty {
            CorePlot(values: cpu.perCore, types: cpu.coreTypes)
        }
        TopAppList(
            apps: snapshot.apps,
            kind: .cpu,
            limit: topAppRows,
            note: "The system total includes kernel work and all processes."
        )
    }
}

private struct MemoryDetail: View {
    let snapshot: SystemSnapshot
    let run: [MetricPoint]
    let topAppRows: Int

    var body: some View {
        let memory = snapshot.memory.value
        HeroCard(
            title: "Memory used",
            value: MetricKind.memory.tileValue(snapshot),
            detail: memory.map { "\($0.used.formattedBytesShort) of \($0.total.formattedBytesShort)" }
                ?? snapshot.memory.unavailableReason,
            tint: Theme.memory,
            run: run
        )
        StatGrid(stats: [
            Stat(label: "App memory", value: memory?.appMemory.formattedBytesShort ?? "--", help: "Memory that apps allocated."),
            Stat(label: "Wired", value: memory?.wired.formattedBytesShort ?? "--", help: "Memory that cannot be compressed or paged out."),
            Stat(label: "Compressed", value: memory?.compressed.formattedBytesShort ?? "--", help: "Memory held by the compressor."),
            Stat(label: "Cached files", value: memory?.cachedFiles.formattedBytesShort ?? "--", help: "Files that macOS can drop."),
            Stat(label: "Free", value: memory?.free.formattedBytesShort ?? "--", help: "Pages that hold nothing."),
            Stat(label: "Available", value: memory?.available.formattedBytesShort ?? "--", help: "Free memory and cached files."),
            Stat(label: "Swap used", value: memory?.swap?.used.formattedBytesShort ?? "--", help: "Memory written to disk."),
            Stat(label: "Total", value: memory?.total.formattedBytesShort ?? "--", help: "Unified memory in this Mac.")
        ])
        TopAppList(apps: snapshot.apps, kind: .memory, limit: topAppRows)
    }
}

private struct GPUDetail: View {
    let snapshot: SystemSnapshot
    let run: [MetricPoint]
    let topAppRows: Int

    var body: some View {
        if let gpu = snapshot.gpu.value {
            HeroCard(
                title: "GPU utilization",
                value: MetricKind.gpu.tileValue(snapshot),
                detail: gpu.utilization == nil ? "Overall GPU utilization not reported" : gpu.model,
                tint: Theme.gpu,
                run: gpu.utilization == nil ? nil : run
            )
            StatGrid(stats: [
                Stat(label: "Renderer", value: gpu.rendererUtilization?.percentString ?? "--", help: "Shading and compute work."),
                Stat(label: "Tiler", value: gpu.tilerUtilization?.percentString ?? "--", help: "Geometry work."),
                Stat(label: "GPU memory", value: gpu.memoryBytes?.formattedBytesShort ?? "--", help: "Unified memory in use by the GPU."),
                Stat(label: "Cores", value: gpu.coreCount.map(String.init) ?? "--", help: "GPU cores.")
            ])
        } else {
            NoticeCard(
                title: snapshot.gpu.isWarming ? "Warming up" : "GPU telemetry unavailable",
                message: snapshot.gpu.unavailableReason
            )
        }
        TopAppList(apps: snapshot.apps, kind: .cpu, limit: topAppRows, note: "macOS does not report per-app GPU use.")
    }
}

private struct PressureDetail: View {
    let snapshot: SystemSnapshot
    let topAppRows: Int

    var body: some View {
        let memory = snapshot.memory.value
        PressureGauge(pressure: snapshot.pressure)
        StatGrid(stats: [
            Stat(label: "Free", value: memory?.free.formattedBytesShort ?? "--", help: "Pages that hold nothing."),
            Stat(label: "Compressed", value: memory?.compressed.formattedBytesShort ?? "--", help: "Memory held by the compressor."),
            Stat(label: "Swap used", value: memory?.swap?.used.formattedBytesShort ?? "--", help: "Memory written to disk."),
            Stat(label: "Cached files", value: memory?.cachedFiles.formattedBytesShort ?? "--", help: "Files that macOS can drop.")
        ])
        TopAppList(apps: snapshot.apps, kind: .impact, limit: topAppRows)
    }
}

/// The three kernel levels. It is not a share of memory in use.
private struct PressureGauge: View {
    let pressure: Metric<MemoryPressure>

    private var title: String {
        pressure.value?.title ?? (pressure.isWarming ? "Warming up" : "Unavailable")
    }

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 2) {
                Text("Memory pressure")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(pressure.value?.tint ?? Theme.textSecondary)
                Text(title)
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(pressure.value?.tint ?? Theme.textPrimary)
                Text(pressure.value.map { "Level \($0.level) of 3, from the macOS kernel" } ?? pressure.unavailableReason ?? " ")
                    .captionStyle()
            }
            .accessibilityElement(children: .combine)

            HStack(spacing: 6) {
                ForEach(MemoryPressure.allCases, id: \.self) { level in
                    let isCurrent = level == pressure.value
                    VStack(spacing: 4) {
                        Capsule()
                            .fill(isCurrent ? level.tint : Theme.track)
                            .frame(height: 8)
                        Text(level.title)
                            .font(.system(size: 11, weight: isCurrent ? .semibold : .regular))
                            .foregroundStyle(isCurrent ? Theme.textPrimary : Theme.textSecondary)
                    }
                    .frame(maxWidth: .infinity)
                    .help(level.helpText)
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(isCurrent ? .isSelected : [])
                }
            }
        }
    }
}

private struct FanDetail: View {
    let snapshot: SystemSnapshot
    let topAppRows: Int

    var body: some View {
        if let fans = snapshot.fans.value {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: max(1, min(2, fans.fans.count))), spacing: 10) {
                ForEach(fans.fans) { fan in
                    FanCard(fan: fan)
                }
            }
        } else if snapshot.hasNoFans {
            NoticeCard(title: "No fans", message: "This Mac reports no fans. It cools itself passively.")
        } else {
            NoticeCard(
                title: snapshot.fans.isWarming ? "Warming up" : "Fan telemetry unavailable",
                message: snapshot.fans.unavailableReason
            )
        }
        TopAppList(apps: snapshot.apps, kind: .impact, limit: topAppRows)
    }
}

private struct FanCard: View {
    let fan: FanReading

    private var value: String {
        switch fan.activity {
        case .stopped, .atMinimum: fan.activity.title
        case .spinning: "\(fan.rpm.formatted()) RPM"
        }
    }

    /// The speed is above, except for a fan at minimum.
    private var detail: String {
        var parts: [String] = []
        if fan.activity == .atMinimum { parts.append("\(fan.rpm.formatted()) RPM") }
        if let minimum = fan.minimumRPM, let maximum = fan.maximumRPM {
            parts.append("Range \(minimum.formatted())–\(maximum.formatted()) RPM")
        }
        return parts.isEmpty ? "Range not reported" : parts.joined(separator: " · ")
    }

    var body: some View {
        Card(title: "Fan \(fan.index)", tint: Theme.fan) {
            Text(value)
                .font(.system(size: 26, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(Theme.textPrimary)
            ValueBar(value: fan.rangePercent, tint: Theme.fan)
            Text(detail)
                .captionStyle()
                .monospacedDigit()
        }
        .help("Current speed and its position in the range that the fan reports")
        .accessibilityElement(children: .combine)
    }
}
