import Foundation
import IOKit

protocol GPURegistryReading {
    /// Keys: `PerformanceStatistics` ([String: Any]), and `model` and `gpu-core-count` if known.
    func acceleratorProperties() throws(TelemetryError) -> [String: Any]
    func invalidateAccelerator()
}

extension GPURegistryReading {
    func invalidateAccelerator() {}
}

final class LiveGPURegistry: GPURegistryReading {
    private var service: io_service_t = 0

    init() {}

    deinit {
        invalidateAccelerator()
    }

    func acceleratorProperties() throws(TelemetryError) -> [String: Any] {
        if service != 0 {
            if let properties = properties(of: service) { return properties }
            invalidateAccelerator()
        }

        var iterator: io_iterator_t = 0
        let result = IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(GPUSnapshot.source), &iterator)
        guard result == KERN_SUCCESS else { throw TelemetryError(reason: "Could not query AGX accelerators (\(result)).") }
        defer { IOObjectRelease(iterator) }

        var foundAccelerator = false
        while case let candidate = IOIteratorNext(iterator), candidate != 0 {
            foundAccelerator = true
            if let properties = properties(of: candidate) {
                service = candidate
                return properties
            }
            IOObjectRelease(candidate)
        }
        throw TelemetryError(
            reason: foundAccelerator
                ? "AGX performance statistics are unavailable."
                : "No AGX accelerator was found."
        )
    }

    func invalidateAccelerator() {
        guard service != 0 else { return }
        IOObjectRelease(service)
        service = 0
    }

    private func properties(of service: io_service_t) -> [String: Any]? {
        guard let statistics = property("PerformanceStatistics", of: service) as? [String: Any],
              GPUUtilization(statistics: statistics) != nil else { return nil }
        var properties: [String: Any] = ["PerformanceStatistics": statistics]
        properties["model"] = property("model", of: service)
        properties["gpu-core-count"] = property("gpu-core-count", of: service)
        return properties
    }

    private func property(_ name: String, of service: io_service_t) -> Any? {
        IORegistryEntryCreateCFProperty(service, name as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }
}
