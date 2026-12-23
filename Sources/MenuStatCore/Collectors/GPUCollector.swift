import Foundation

final class GPUCollector {
    private let registry: any GPURegistryReading
    private let time: any TimeSource

    init(registry: any GPURegistryReading, time: any TimeSource) {
        self.registry = registry
        self.time = time
    }

    func sample() -> Metric<GPUSnapshot> {
        let state: MetricState<GPUSnapshot>
        do {
            state = try .available(snapshot(from: registry.acceleratorProperties()))
        } catch {
            registry.invalidateAccelerator()
            state = .unavailable(reason: error.reason)
        }
        return Metric(state, updatedAt: time.wallDate())
    }

    private func snapshot(from properties: [String: Any]) throws(TelemetryError) -> GPUSnapshot {
        guard let statistics = properties["PerformanceStatistics"] as? [String: Any],
              let utilization = GPUUtilization(statistics: statistics)
        else {
            throw TelemetryError(reason: "AGX utilization counters are unavailable.")
        }
        return GPUSnapshot(
            utilization: utilization.device, rendererUtilization: utilization.renderer, tilerUtilization: utilization.tiler,
            memoryBytes: unsignedInteger(statistics["In use system memory"]),
            coreCount: unsignedInteger(properties["gpu-core-count"]).flatMap(Int.init(exactly:)),
            model: model(properties["model"])
        )
    }

    private func unsignedInteger(_ value: Any?) -> UInt64? {
        switch value {
        case let number as NSNumber: UInt64(number.stringValue)
        case let string as String: UInt64(string)
        default: nil
        }
    }

    private func model(_ value: Any?) -> String? {
        let decoded: String? = switch value {
        case let string as String: string
        case let data as Data: String(bytes: data.prefix { $0 != 0 }, encoding: .utf8)
        default: nil
        }
        guard let trimmed = decoded?.trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters)), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}
