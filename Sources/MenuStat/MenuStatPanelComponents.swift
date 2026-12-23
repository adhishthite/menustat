import MenuStatCore
import SwiftUI

// MARK: - Containers and text

struct Card<Content: View>: View {
    var title: String?
    var tint = Theme.textPrimary
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(tint)
                    .accessibilityAddTraits(.isHeader)
            }
            content
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: .rect(cornerRadius: Theme.cardRadius))
    }
}

extension View {
    /// The smallest text in the app.
    func captionStyle() -> some View {
        font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
    }
}

/// A card for a state without readings. It is neutral on purpose: a missing sensor is not an alert.
struct NoticeCard: View {
    let title: String
    var message: String?

    var body: some View {
        Card(title: title) {
            if let message {
                Text(message)
                    .captionStyle()
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct Stat: Identifiable {
    let label: String
    let value: String
    var help: String?

    var id: String {
        label
    }
}

/// Equal columns. Use a multiple of `columns` items, so no item is left alone in a row.
struct StatGrid: View {
    let stats: [Stat]
    var columns = 4

    var body: some View {
        Card {
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .leading), count: columns),
                alignment: .leading,
                spacing: 12
            ) {
                ForEach(stats) { stat in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(stat.label)
                            .captionStyle()
                        Text(stat.value)
                            .font(.system(size: 13, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(Theme.textPrimary)
                    }
                    .lineLimit(1)
                    .help(stat.help ?? "\(stat.label): \(stat.value)")
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

/// A horizontal bar on the track color.
struct ValueBar: View {
    let value: Double?
    let tint: ThemeColor

    var body: some View {
        Capsule()
            .fill(Theme.track)
            .frame(height: 4)
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    Capsule()
                        .fill(tint)
                        .frame(width: proxy.size.width * max(0, min(1, value ?? 0)))
                }
            }
            .accessibilityHidden(true)
    }
}

// MARK: - Trend

enum Trend {
    /// A longer pause means that sampling stopped, so the points are not one trend.
    static let maximumGap: TimeInterval = 90

    /// The newest points without a gap. `asOf` is the current time, so an old run is not shown as current.
    static func trailingRun(_ points: [MetricPoint], asOf: Date) -> [MetricPoint] {
        var start = points.endIndex
        var newer = asOf
        while start > points.startIndex, newer.timeIntervalSince(points[start - 1].date) <= maximumGap {
            start -= 1
            newer = points[start].date
        }
        return Array(points[start...])
    }

    static func spanLabel(_ run: [MetricPoint]) -> String {
        guard let first = run.first, let last = run.last else { return "" }
        let seconds = Int(last.date.timeIntervalSince(first.date).rounded())
        if seconds < 60 { return "Last \(seconds)s" }
        if seconds < 3600 {
            return seconds.isMultiple(of: 60) ? "Last \(seconds / 60)m" : "Last \(seconds / 60)m \(seconds % 60)s"
        }
        return "Last \(seconds / 3600)h \((seconds % 3600) / 60)m"
    }
}

/// A sparkline on a fixed 0...100% scale, with time on the x axis.
struct Sparkline: View {
    let run: [MetricPoint]
    let tint: ThemeColor

    var body: some View {
        if run.count < 2 {
            Text("Collecting trend…")
                .captionStyle()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(alignment: .trailing, spacing: 3) {
                GeometryReader { proxy in
                    path(in: proxy.size)
                        .stroke(tint, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                }
                .padding(.vertical, 1)
                .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 1) }
                .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1) }
                Text("\(Trend.spanLabel(run)) · 0–100%")
                    .captionStyle()
                    .monospacedDigit()
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Trend")
            .accessibilityValue("\(Trend.spanLabel(run)), now \(run.last?.value.percentString ?? "--")")
        }
    }

    private func path(in size: CGSize) -> Path {
        guard let first = run.first?.date, let last = run.last?.date, last > first else { return Path() }
        let span = last.timeIntervalSince(first)
        return Path { path in
            path.addLines(run.map { point in
                CGPoint(
                    x: size.width * point.date.timeIntervalSince(first) / span,
                    y: size.height * (1 - max(0, min(1, point.value)))
                )
            })
        }
    }
}

/// The current value of a metric, large, next to its trend.
struct HeroCard: View {
    let title: String
    let value: String
    var detail: String?
    let tint: ThemeColor
    /// `nil` if this value has no trend, so no sparkline.
    let run: [MetricPoint]?

    var body: some View {
        Card {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(tint)
                    Text(value)
                        .font(.system(size: 34, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textPrimary)
                    if let detail {
                        Text(detail)
                            .captionStyle()
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(width: 170, alignment: .leading)
                .accessibilityElement(children: .combine)

                if let run {
                    Sparkline(run: run, tint: tint)
                        .frame(height: 62)
                } else {
                    Spacer(minLength: 0)
                }
            }
        }
    }
}

// MARK: - Cores

struct CoreReading: Identifiable, Equatable {
    /// The logical CPU number.
    let slot: Int
    /// The number among cores of the same type.
    let ordinal: Int
    let type: CPUCoreType
    let value: Double

    var id: Int {
        slot
    }

    var label: String {
        switch type {
        case .performance: "P\(ordinal)"
        case .efficiency: "E\(ordinal)"
        case .unknown: "\(slot)"
        }
    }

    var name: String {
        switch type {
        case .performance: "Performance core \(ordinal) (logical CPU \(slot))"
        case .efficiency: "Efficiency core \(ordinal) (logical CPU \(slot))"
        case .unknown: "Logical CPU \(slot)"
        }
    }
}

struct CoreGroup: Identifiable, Equatable {
    let type: CPUCoreType
    let cores: [CoreReading]

    var id: CPUCoreType {
        type
    }

    var title: String {
        switch type {
        case .performance: "Performance cores"
        case .efficiency: "Efficiency cores"
        case .unknown: "Cores"
        }
    }

    /// Performance, then efficiency, then unknown. Cores keep their logical order in each group.
    static func groups(values: [Double], types: [CPUCoreType]) -> [CoreGroup] {
        [CPUCoreType.performance, .efficiency, .unknown].compactMap { type in
            let slots = values.indices.filter { ($0 < types.count ? types[$0] : .unknown) == type }
            guard !slots.isEmpty else { return nil }
            let cores = slots.enumerated().map { CoreReading(slot: $0.element, ordinal: $0.offset, type: type, value: values[$0.element]) }
            return CoreGroup(type: type, cores: cores)
        }
    }
}

struct CorePlot: View {
    /// Above this, each core type gets its own wrapped grid.
    static let singleRowLimit = 12

    let values: [Double]
    let types: [CPUCoreType]

    var body: some View {
        let groups = CoreGroup.groups(values: values, types: types)
        Card {
            if values.count <= Self.singleRowLimit {
                header("Per-core activity", detail: summary(groups))
                HStack(alignment: .bottom, spacing: 6) {
                    ForEach(groups.flatMap(\.cores)) { core in
                        CoreColumn(core: core, height: 40, showsLabel: true)
                    }
                }
            } else {
                ForEach(groups) { group in
                    header(group.title, detail: "\(group.cores.count)")
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: Self.singleRowLimit), spacing: 6) {
                        ForEach(group.cores) { core in
                            CoreColumn(core: core, height: 22, showsLabel: false)
                        }
                    }
                }
            }
        }
    }

    private func header(_ title: String, detail: String) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Text(detail)
                .captionStyle()
        }
    }

    private func summary(_ groups: [CoreGroup]) -> String {
        groups.map { group in
            switch group.type {
            case .performance: "\(group.cores.count) performance"
            case .efficiency: "\(group.cores.count) efficiency"
            case .unknown: "\(group.cores.count) cores"
            }
        }
        .joined(separator: " · ")
    }
}

private struct CoreColumn: View {
    /// A core this busy is drawn in the alert color.
    private static let hotThreshold = 0.88

    let core: CoreReading
    let height: CGFloat
    let showsLabel: Bool

    private var tint: ThemeColor {
        if core.value >= Self.hotThreshold { return Theme.critical }
        return core.type == .efficiency ? Theme.memory : Theme.cpu
    }

    /// A load above zero draws a bar, so it must not read as zero.
    private var percentLabel: String {
        guard core.value > 0, core.value.percentString == 0.0.percentString else { return core.value.percentString }
        return "<\(0.01.percentString)"
    }

    var body: some View {
        VStack(spacing: 2) {
            RoundedRectangle(cornerRadius: 3)
                .fill(Theme.track)
                .frame(height: height)
                .overlay(alignment: .bottom) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(tint)
                        .frame(height: core.value > 0 ? max(2, height * min(1, core.value)) : 0)
                }
            Text(percentLabel)
                .font(.system(size: 11, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
                .fixedSize()
            if showsLabel {
                Text(core.label)
                    .captionStyle()
            }
        }
        .frame(maxWidth: .infinity)
        .help("\(core.name): \(percentLabel)")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(core.name)
        .accessibilityValue(percentLabel)
    }
}

// MARK: - Top apps

enum TopAppKind {
    case cpu
    case memory
    case impact

    var tint: ThemeColor {
        switch self {
        case .cpu: Theme.cpu
        case .memory: Theme.memory
        case .impact: Theme.pressure
        }
    }

    var title: String {
        switch self {
        case .cpu: "Top apps by CPU"
        case .memory: "Top apps by memory"
        case .impact: "Top apps by CPU and memory"
        }
    }

    var help: String {
        switch self {
        case .cpu: "Apps grouped by sampled CPU time. 100% is one fully used core."
        case .memory: "Apps grouped by memory footprint."
        case .impact: "Apps ranked by CPU activity and their share of physical memory."
        }
    }
}

enum AppRows {
    /// The bar length, relative to the largest visible value.
    static func barRatio(_ value: Double, maximum: Double) -> Double {
        maximum > 0 ? max(0, min(1, value / maximum)) : 0
    }

    /// For apps that share a name, the folder that tells them apart. Keyed by app ID.
    static func folders(for apps: [AppUsage], home: String = NSHomeDirectory()) -> [String: String] {
        let shared = Dictionary(grouping: apps, by: \.name).values.filter { $0.count > 1 }.joined()
        return shared.reduce(into: [:]) { folders, app in
            guard let path = app.path else { return }
            let folder = (path as NSString).deletingLastPathComponent
            folders[app.id] = folder == home || folder.hasPrefix(home + "/") ? "~" + folder.dropFirst(home.count) : folder
        }
    }
}

struct TopAppList: View {
    let apps: Metric<AppUsageSnapshot>
    let kind: TopAppKind
    let limit: Int
    var note: String?

    private var visibleApps: [AppUsage] {
        let ranked = switch kind {
        case .cpu: apps.value?.topCPU
        case .memory: apps.value?.topMemory
        case .impact: apps.value?.topImpact
        }
        return Array((ranked ?? []).prefix(max(1, limit)))
    }

    private var emptyText: String {
        if apps.isWarming { return "Warming up" }
        guard let snapshot = apps.value else { return "App usage is unavailable." }
        return kind != .memory && snapshot.cpuWindow == nil ? "Warming up" : "No app usage yet."
    }

    var body: some View {
        let visibleApps = visibleApps
        let maximum = visibleApps.map(value(of:)).max() ?? 0
        let folders = AppRows.folders(for: visibleApps)
        Card(title: kind.title) {
            if visibleApps.isEmpty {
                Text(emptyText)
                    .captionStyle()
                    .frame(maxWidth: .infinity, minHeight: 28)
            } else {
                VStack(spacing: 2) {
                    ForEach(Array(visibleApps.enumerated()), id: \.element.id) { index, app in
                        TopAppRow(
                            rank: index + 1,
                            app: app,
                            folder: folders[app.id],
                            trailing: trailing(for: app),
                            ratio: AppRows.barRatio(value(of: app), maximum: maximum),
                            tint: kind.tint
                        )
                    }
                }
            }
            if let visibility = apps.value?.visibility {
                Text(visibility.disclosure)
                    .captionStyle()
            }
            if let note {
                Text(note)
                    .captionStyle()
            }
        }
        .help(kind.help)
    }

    private func value(of app: AppUsage) -> Double {
        switch kind {
        case .cpu: app.cpuPercent ?? 0
        case .memory: Double(app.memoryBytes)
        case .impact: app.impactScore ?? 0
        }
    }

    private func trailing(for app: AppUsage) -> String {
        switch kind {
        case .cpu: app.cpuLabel
        case .memory: app.memoryBytes.formattedBytesShort
        case .impact: app.impactDisplay
        }
    }
}

private struct TopAppRow: View {
    let rank: Int
    let app: AppUsage
    let folder: String?
    let trailing: String
    let ratio: Double
    let tint: ThemeColor

    var body: some View {
        HStack(spacing: 10) {
            Text("\(rank)")
                .captionStyle()
                .monospacedDigit()
                .frame(width: 18, alignment: .trailing)
            VStack(alignment: .leading, spacing: 0) {
                Text(app.name)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if let folder {
                    Text(folder)
                        .captionStyle()
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            Spacer()
            Text(trailing)
                .font(.system(size: 13, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(Theme.textPrimary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, folder == nil ? 0 : 3)
        .frame(minHeight: 28)
        .background(alignment: .leading) {
            GeometryReader { proxy in
                RoundedRectangle(cornerRadius: 5)
                    .fill(tint.opacity(Theme.rowFillOpacity))
                    .frame(width: proxy.size.width * ratio)
            }
        }
        .help(app.path ?? app.name)
        .accessibilityElement(children: .combine)
    }
}
