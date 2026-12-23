import XCTest
@testable import MenuStatCore

final class GPUCollectorTests: XCTestCase {
    func testReadsPerformanceStatisticsAndClampsUtilization() throws {
        let registry = FakeGPURegistry()
        registry.properties = [
            "PerformanceStatistics": [
                "Device Utilization %": 125,
                "Renderer Utilization %": -10,
                "Tiler Utilization %": 25.5,
                "In use system memory": 417_136_640
            ],
            "model": Data("Apple M1 Pro\0ignored".utf8),
            "gpu-core-count": 14
        ]

        let time = FakeTimeSource()
        let metric = GPUCollector(registry: registry, time: time).sample()
        let gpu = try XCTUnwrap(metric.value)
        XCTAssertEqual(gpu.utilization, 1)
        XCTAssertEqual(gpu.rendererUtilization, 0)
        XCTAssertEqual(gpu.tilerUtilization, 0.255)
        XCTAssertEqual(gpu.memoryBytes, 417_136_640)
        XCTAssertEqual(gpu.coreCount, 14)
        XCTAssertEqual(gpu.model, "Apple M1 Pro")
        XCTAssertEqual(metric.updatedAt, time.wall)
        XCTAssertEqual(registry.invalidations, 0)
    }

    func testBlankModelsAreAbsent() throws {
        let registry = FakeGPURegistry()
        let collector = GPUCollector(registry: registry, time: FakeTimeSource())
        registry.properties = ["PerformanceStatistics": ["Device Utilization %": 35]]
        for model in ["", " \t", Data([0])] as [Any] {
            registry.properties["model"] = model
            let gpu = try XCTUnwrap(collector.sample().value)
            XCTAssertNil(gpu.model)
        }
    }

    func testRendererOrTilerAloneMakesGPUAvailable() throws {
        let registry = FakeGPURegistry()
        let collector = GPUCollector(registry: registry, time: FakeTimeSource())
        registry.properties = ["PerformanceStatistics": ["Renderer Utilization %": 24]]
        let renderer = try XCTUnwrap(collector.sample().value)
        XCTAssertNil(renderer.utilization)
        XCTAssertEqual(renderer.rendererUtilization, 0.24)
        XCTAssertNil(renderer.tilerUtilization)

        registry.properties = ["PerformanceStatistics": ["Tiler Utilization %": 0]]
        let tiler = try XCTUnwrap(collector.sample().value)
        XCTAssertNil(tiler.utilization)
        XCTAssertNil(tiler.rendererUtilization)
        XCTAssertEqual(tiler.tilerUtilization, 0)
    }

    func testMissingOrEmptyStatisticsInvalidateAcceleratorAndAllowRecovery() {
        let registry = FakeGPURegistry()
        let collector = GPUCollector(registry: registry, time: FakeTimeSource())
        registry.error = TelemetryError(reason: "No AGX accelerator was found.")
        XCTAssertEqual(collector.sample().unavailableReason, registry.error?.reason)

        registry.error = nil
        registry.properties = ["PerformanceStatistics": [:], "Nested": ["Device Utilization %": 70]]
        XCTAssertNotNil(collector.sample().unavailableReason)
        XCTAssertEqual(registry.invalidations, 2)

        registry.properties = ["PerformanceStatistics": ["Device Utilization %": 35]]
        XCTAssertEqual(collector.sample().value?.utilization, 0.35)
    }
}
