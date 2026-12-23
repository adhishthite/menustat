public enum FanActivity: Sendable, Equatable {
    case stopped
    case atMinimum
    case spinning
}

public struct FanReading: Sendable, Equatable, Identifiable {
    static let stoppedThresholdRPM = 1
    static let minimumToleranceRPM = 50

    /// The physical SMC index: 1 for `F1Ac`, even if `F0Ac` could not be read.
    public let index: Int
    public let rpm: Int
    public let minimumRPM: Int?
    public let maximumRPM: Int?

    public init(index: Int, rpm: Int, minimumRPM: Int?, maximumRPM: Int?) {
        self.index = index
        self.rpm = rpm
        self.minimumRPM = minimumRPM
        self.maximumRPM = maximumRPM
    }

    public var id: Int { index }

    public var activity: FanActivity {
        if rpm < Self.stoppedThresholdRPM { return .stopped }
        if let minimumRPM, minimumRPM >= 0, Double(rpm) - Double(minimumRPM) <= Double(Self.minimumToleranceRPM) {
            return .atMinimum
        }
        return .spinning
    }

    /// Position in the reported range, 0...1. `nil` unless SMC reported both bounds. Use `activity` to tell stopped from minimum.
    public var rangePercent: Double? {
        guard let minimumRPM, minimumRPM >= 0, let maximumRPM, maximumRPM > minimumRPM else { return nil }
        let offset = Double(rpm) - Double(minimumRPM)
        return min(max(offset / Double(maximumRPM - minimumRPM), 0), 1)
    }
}

/// `fans` is not empty and is sorted by `index`.
public struct FanSnapshot: Sendable, Equatable {
    public let fans: [FanReading]

    public init(fans: [FanReading]) {
        self.fans = fans
    }

    public var isMoving: Bool { fans.contains { $0.activity != .stopped } }

    /// Mean of the known range positions. `nil` if no fan has a known range.
    public var averageRangePercent: Double? {
        let known = fans.compactMap(\.rangePercent)
        return known.isEmpty ? nil : known.reduce(0, +) / Double(known.count)
    }
}

/// How the last fan read was done. Present also when fan data is unavailable.
public struct FanDiagnostics: Sendable, Equatable {
    public let source: String
    /// Only the keys that were sent to SMC, in order.
    public let attemptedKeys: [String]
    /// The `FNum` value of the open connection, or `nil` if it was not read.
    public let reportedFanCount: Int?

    public init(source: String, attemptedKeys: [String], reportedFanCount: Int?) {
        self.source = source
        self.attemptedKeys = attemptedKeys
        self.reportedFanCount = reportedFanCount
    }

    public static let none = FanDiagnostics(source: "AppleSMC", attemptedKeys: [], reportedFanCount: nil)
}

public struct FanSample: Sendable, Equatable {
    public let metric: Metric<FanSnapshot>
    public let diagnostics: FanDiagnostics

    public init(metric: Metric<FanSnapshot>, diagnostics: FanDiagnostics) {
        self.metric = metric
        self.diagnostics = diagnostics
    }
}
