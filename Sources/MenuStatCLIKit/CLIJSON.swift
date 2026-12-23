import Foundation
import MenuStatCore

private let cliSchemaVersion = 2

enum CLIJSON {
    static func snapshot(_ snapshot: SystemSnapshot) throws -> String {
        try encode(SnapshotPayload(snapshot: snapshot))
    }

    static func top(_ snapshot: SystemSnapshot, sort: TopSort, limit: Int) throws -> String {
        let apps = CLIRenderer.topApps(snapshot: snapshot, sort: sort, limit: limit)
        let measured = snapshot.apps.value != nil && (sort == .memory || snapshot.apps.value?.cpuWindow != nil)
        let payload = TopPayload(
            sort: sort.rawValue,
            apps: Nullable(wrappedValue: measured ? apps.map(AppPayload.init) : nil),
            visibility: Nullable(wrappedValue: snapshot.apps.value.map { VisibilityPayload($0.visibility) }),
            cpuWindowSeconds: Nullable(wrappedValue: snapshot.apps.value?.cpuWindow?.rounded(toScale: 1000))
        )
        let metric = snapshot.apps.value != nil && !measured
            ? Metric(.warming, updatedAt: snapshot.apps.updatedAt)
            : snapshot.apps
        return try encode(MetricPayload(metric, fields: payload, includeSchemaVersion: true))
    }

    static func fans(_ sample: FanSample) throws -> String {
        try encode(fanPayload(sample.metric, diagnostics: sample.diagnostics, includeSchemaVersion: true))
    }

    private static func encode(_ payload: some Encodable) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(payload)
        return String(bytes: data, encoding: .utf8) ?? ""
    }
}

/// Unmeasured values use explicit JSON null. Optional metric metadata can be omitted.
@propertyWrapper
private struct Nullable<Value: Encodable>: Encodable {
    var wrappedValue: Value?

    func encode(to encoder: Encoder) throws {
        try wrappedValue.encode(to: encoder)
    }
}

private struct MetricPayload<Fields: Encodable>: Encodable {
    private enum CodingKeys: String, CodingKey {
        case state
        case reason
        case updatedAt
        case schemaVersion
    }

    private let state: String
    private let reason: String?
    private let updatedAt: Date?
    private let fields: Fields
    private let includeSchemaVersion: Bool

    init(_ metric: Metric<some Sendable>, fields: Fields, includeSchemaVersion: Bool = false) {
        state = switch metric.state {
        case .warming: "warming"
        case .available: "available"
        case .unavailable: "unavailable"
        }
        reason = metric.unavailableReason
        updatedAt = metric.updatedAt
        self.fields = fields
        self.includeSchemaVersion = includeSchemaVersion
    }

    func encode(to encoder: Encoder) throws {
        try fields.encode(to: encoder)
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(state, forKey: .state)
        try container.encodeIfPresent(reason, forKey: .reason)
        try container.encodeIfPresent(updatedAt, forKey: .updatedAt)
        if includeSchemaVersion {
            try container.encode(cliSchemaVersion, forKey: .schemaVersion)
        }
    }
}

private struct SnapshotPayload: Encodable {
    let schemaVersion = cliSchemaVersion
    let updatedAt: Date
    let cpu: MetricPayload<CPUPayload>
    let memory: MetricPayload<MemoryPayload>
    let gpu: MetricPayload<GPUPayload>
    let pressure: MetricPayload<PressurePayload>
    let fans: MetricPayload<FansPayload>
    let apps: MetricPayload<AppsPayload>
    let uptime: MetricPayload<UptimePayload>

    init(snapshot: SystemSnapshot) {
        updatedAt = snapshot.updatedAt
        cpu = MetricPayload(snapshot.cpu, fields: CPUPayload(snapshot.cpu.value, chip: snapshot.chip))
        memory = MetricPayload(snapshot.memory, fields: MemoryPayload(snapshot.memory.value))
        gpu = MetricPayload(snapshot.gpu, fields: GPUPayload(snapshot.gpu.value))
        pressure = MetricPayload(snapshot.pressure, fields: PressurePayload(
            level: Nullable(wrappedValue: snapshot.pressure.value?.level),
            title: Nullable(wrappedValue: snapshot.pressure.value?.title)
        ))
        fans = fanPayload(snapshot.fans, diagnostics: snapshot.fanDiagnostics)
        apps = MetricPayload(snapshot.apps, fields: AppsPayload(snapshot.apps.value))
        uptime = MetricPayload(snapshot.uptime, fields: UptimePayload(
            sinceBootSeconds: Nullable(wrappedValue: snapshot.uptime.value?.sinceBoot.rounded(toScale: 10)),
            awakeSeconds: Nullable(wrappedValue: snapshot.uptime.value?.awake.rounded(toScale: 10))
        ))
    }
}

private struct CPUPayload: Encodable {
    @Nullable var totalPercent: Double?
    @Nullable var userPercent: Double?
    @Nullable var systemPercent: Double?
    @Nullable var idlePercent: Double?
    @Nullable var nicePercent: Double?
    @Nullable var busiestCorePercent: Double?
    @Nullable var perCorePercent: [Double]?
    @Nullable var chipName: String?
    @Nullable var coreTypes: [String]?
    let coreCount: Int

    init(_ cpu: CPUSnapshot?, chip: ChipInfo) {
        totalPercent = cpu?.total.percentValue
        userPercent = cpu?.user.percentValue
        systemPercent = cpu?.system.percentValue
        idlePercent = cpu?.idle.percentValue
        nicePercent = cpu?.nice.percentValue
        busiestCorePercent = cpu?.busiestCore?.percentValue
        perCorePercent = cpu?.perCore.map(\.percentValue)
        chipName = chip.name
        coreTypes = chip.coreTypes.allSatisfy { $0 == .unknown } ? nil : chip.coreTypes.map(\.rawValue)
        coreCount = chip.logicalCoreCount
    }
}

private struct MemoryPayload: Encodable {
    @Nullable var totalBytes: UInt64?
    @Nullable var usedBytes: UInt64?
    @Nullable var freeBytes: UInt64?
    @Nullable var availableBytes: UInt64?
    @Nullable var appMemoryBytes: UInt64?
    @Nullable var cachedFilesBytes: UInt64?
    @Nullable var activeBytes: UInt64?
    @Nullable var inactiveBytes: UInt64?
    @Nullable var wiredBytes: UInt64?
    @Nullable var compressedBytes: UInt64?
    @Nullable var speculativeBytes: UInt64?
    @Nullable var swapUsedBytes: UInt64?
    @Nullable var swapTotalBytes: UInt64?
    @Nullable var usedPercent: Double?
    @Nullable var availablePercent: Double?
    @Nullable var pageSizeBytes: UInt64?

    init(_ memory: MemorySnapshot?) {
        totalBytes = memory?.total
        usedBytes = memory?.used
        freeBytes = memory?.free
        availableBytes = memory?.available
        appMemoryBytes = memory?.appMemory
        cachedFilesBytes = memory?.cachedFiles
        activeBytes = memory?.active
        inactiveBytes = memory?.inactive
        wiredBytes = memory?.wired
        compressedBytes = memory?.compressed
        speculativeBytes = memory?.speculative
        swapUsedBytes = memory?.swap?.used
        swapTotalBytes = memory?.swap?.total
        usedPercent = memory?.usedPercent.percentValue
        availablePercent = memory?.availablePercent.percentValue
        pageSizeBytes = memory?.pageSize
    }
}

private struct GPUPayload: Encodable {
    @Nullable var utilizationPercent: Double?
    @Nullable var rendererUtilizationPercent: Double?
    @Nullable var tilerUtilizationPercent: Double?
    @Nullable var memoryBytes: UInt64?
    @Nullable var coreCount: Int?
    @Nullable var model: String?
    let source = GPUSnapshot.source

    init(_ gpu: GPUSnapshot?) {
        utilizationPercent = gpu?.utilization?.percentValue
        rendererUtilizationPercent = gpu?.rendererUtilization?.percentValue
        tilerUtilizationPercent = gpu?.tilerUtilization?.percentValue
        memoryBytes = gpu?.memoryBytes
        coreCount = gpu?.coreCount
        model = gpu?.model
    }
}

private struct PressurePayload: Encodable {
    @Nullable var level: Int?
    @Nullable var title: String?
}

private struct UptimePayload: Encodable {
    @Nullable var sinceBootSeconds: Double?
    @Nullable var awakeSeconds: Double?
}

private func fanPayload(
    _ metric: Metric<FanSnapshot>,
    diagnostics: FanDiagnostics,
    includeSchemaVersion: Bool = false
) -> MetricPayload<FansPayload> {
    MetricPayload(
        metric,
        fields: FansPayload(
            fans: Nullable(wrappedValue: metric.value?.fans.map(FanPayload.init)),
            diagnostics: FanDiagnosticsPayload(diagnostics)
        ),
        includeSchemaVersion: includeSchemaVersion
    )
}

private struct FansPayload: Encodable {
    @Nullable var fans: [FanPayload]?
    let diagnostics: FanDiagnosticsPayload
}

private struct FanPayload: Encodable {
    let index: Int
    let rpm: Int
    @Nullable var minRpm: Int?
    @Nullable var maxRpm: Int?
    let activity: String
    @Nullable var rangePercent: Double?

    init(_ fan: FanReading) {
        index = fan.index
        rpm = fan.rpm
        minRpm = fan.minimumRPM
        maxRpm = fan.maximumRPM
        activity = switch fan.activity {
        case .stopped: "off"
        case .atMinimum: "minimum"
        case .spinning: "spinning"
        }
        rangePercent = fan.rangePercent?.percentValue
    }
}

private struct FanDiagnosticsPayload: Encodable {
    let source: String
    let attemptedKeys: [String]
    @Nullable var reportedFanCount: Int?

    init(_ diagnostics: FanDiagnostics) {
        source = diagnostics.source
        attemptedKeys = diagnostics.attemptedKeys
        reportedFanCount = diagnostics.reportedFanCount
    }
}

private struct AppsPayload: Encodable {
    private static let snapshotAppLimit = 12

    @Nullable var topCpu: [AppPayload]?
    @Nullable var topMemory: [AppPayload]?
    @Nullable var topImpact: [AppPayload]?
    @Nullable var visibility: VisibilityPayload?
    @Nullable var cpuWindowSeconds: Double?

    init(_ apps: AppUsageSnapshot?) {
        topCpu = apps?.cpuWindow == nil ? nil : apps?.topCPU.prefix(Self.snapshotAppLimit).map(AppPayload.init)
        topMemory = apps?.topMemory.prefix(Self.snapshotAppLimit).map(AppPayload.init)
        topImpact = apps?.cpuWindow == nil ? nil : apps?.topImpact.prefix(Self.snapshotAppLimit).map(AppPayload.init)
        visibility = apps.map { VisibilityPayload($0.visibility) }
        cpuWindowSeconds = apps?.cpuWindow?.rounded(toScale: 1000)
    }
}

private struct TopPayload: Encodable {
    let sort: String
    @Nullable var apps: [AppPayload]?
    @Nullable var visibility: VisibilityPayload?
    @Nullable var cpuWindowSeconds: Double?
}

private struct AppPayload: Encodable {
    let name: String
    @Nullable var path: String?
    let processCount: Int
    @Nullable var cpuPercent: Double?
    let memoryBytes: UInt64
    @Nullable var impactScore: Double?

    init(_ app: AppUsage) {
        name = app.name
        path = app.path
        processCount = app.processCount
        cpuPercent = app.cpuPercent?.rounded(toScale: 10)
        memoryBytes = app.memoryBytes
        impactScore = app.impactScore?.rounded(toScale: 10)
    }
}

private struct VisibilityPayload: Encodable {
    let accessibleProcessCount: Int
    let inaccessibleProcessCount: Int
    let totalProcessCount: Int
    let scope: String

    init(_ visibility: ProcessVisibility) {
        accessibleProcessCount = visibility.accessibleProcessCount
        inaccessibleProcessCount = visibility.inaccessibleProcessCount
        totalProcessCount = visibility.totalProcessCount
        scope = visibility.scope.rawValue
    }
}

private extension Double {
    func rounded(toScale scale: Double) -> Double {
        (self * scale).rounded() / scale
    }

    var percentValue: Double {
        (self * 1000).rounded() / 10
    }
}
