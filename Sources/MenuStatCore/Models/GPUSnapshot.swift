import Foundation

/// AGX counters. At least one of the three utilization values is non-nil. A nil value was not reported and is not zero.
public struct GPUSnapshot: Sendable, Equatable {
    public let utilization: Double?
    public let rendererUtilization: Double?
    public let tilerUtilization: Double?
    public let memoryBytes: UInt64?
    public let coreCount: Int?
    public let model: String?

    public static let source = "AGXAccelerator"

    public init(
        utilization: Double?, rendererUtilization: Double?, tilerUtilization: Double?,
        memoryBytes: UInt64?, coreCount: Int?, model: String?
    ) {
        self.utilization = utilization
        self.rendererUtilization = rendererUtilization
        self.tilerUtilization = tilerUtilization
        self.memoryBytes = memoryBytes
        self.coreCount = coreCount
        self.model = model
    }
}

struct GPUUtilization {
    let device: Double?
    let renderer: Double?
    let tiler: Double?

    init?(statistics: [String: Any]) {
        device = Self.percent(statistics["Device Utilization %"])
        renderer = Self.percent(statistics["Renderer Utilization %"])
        tiler = Self.percent(statistics["Tiler Utilization %"])
        guard device != nil || renderer != nil || tiler != nil else { return nil }
    }

    private static func percent(_ value: Any?) -> Double? {
        guard let percent = value as? NSNumber, percent.doubleValue.isFinite else { return nil }
        return min(max(percent.doubleValue / 100, 0), 1)
    }
}
