import Foundation

/// The state of one metric. A value exists only when a real read, and a real baseline where one is needed, produced it.
public enum MetricState<Value: Sendable>: Sendable {
    case warming
    case available(Value)
    case unavailable(reason: String)
}

/// A metric state and the time of the read that produced it.
public struct Metric<Value: Sendable>: Sendable {
    public let state: MetricState<Value>
    /// `nil` only if the metric was never sampled.
    public let updatedAt: Date?

    public init(_ state: MetricState<Value>, updatedAt: Date?) {
        self.state = state
        self.updatedAt = updatedAt
    }

    public static var notSampled: Metric { Metric(.warming, updatedAt: nil) }

    public var value: Value? {
        if case let .available(value) = state { value } else { nil }
    }

    public var unavailableReason: String? {
        if case let .unavailable(reason) = state { reason } else { nil }
    }

    public var isWarming: Bool {
        if case .warming = state { true } else { false }
    }
}

extension MetricState: Equatable where Value: Equatable {}
extension Metric: Equatable where Value: Equatable {}

struct TelemetryError: Error, Equatable {
    let reason: String
}
