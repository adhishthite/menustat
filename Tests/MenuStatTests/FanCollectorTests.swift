import Darwin
import XCTest
@testable import MenuStatCore

final class FanCollectorTests: XCTestCase {
    private let endpoint = "AppleSMCKeysEndpoint"
    private let fallback = "AppleSMC"

    func testSMCABILayout() {
        XCTAssertEqual(MemoryLayout<SMCParamStruct>.size, 80)
        XCTAssertEqual(MemoryLayout<SMCParamStruct>.offset(of: \.keyInfo), 28)
        XCTAssertEqual(MemoryLayout<SMCParamStruct>.offset(of: \.result), 40)
        XCTAssertEqual(MemoryLayout<SMCParamStruct>.offset(of: \.data8), 42)
        XCTAssertEqual(MemoryLayout<SMCParamStruct>.offset(of: \.bytes), 48)
    }

    func testRejectsSMCResultErrorsAndInvalidDataSizes() {
        for invalidKey in [
            FakeSMCKey(type: "ui8 ", bytes: [100], infoResult: 132),
            FakeSMCKey(type: "ui8 ", bytes: [100], readResult: 132),
            FakeSMCKey(type: "ui8 ", bytes: [100], size: 0),
            FakeSMCKey(type: "ui8 ", bytes: [100], size: 33),
            FakeSMCKey(type: "ui16", bytes: [100])
        ] {
            let connection = FakeSMCConnection()
            connection.keys["F0Ac"] = invalidKey
            let result = collector(with: connection).sample()

            XCTAssertNotNil(result.metric.unavailableReason, "\(invalidKey)")
            XCTAssertEqual(result.diagnostics.attemptedKeys, ["FNum", "F0Ac"])
            if invalidKey.infoResult != 0 || invalidKey.size == 0 || invalidKey.size == 33 {
                XCTAssertEqual(connection.byteKeys, ["FNum"])
            }
        }
    }

    func testDecodesRPMByDeclaredType() {
        let cases: [(FakeSMCKey, Int)] = [
            (.float(2300.5), 2301),
            (FakeSMCKey(type: "fpe2", bytes: [0x23, 0xF0]), 2300),
            (FakeSMCKey(type: "sp78", bytes: [0x7F, 0x80]), 128),
            (.byte(99), 99),
            (FakeSMCKey(type: "ui16", bytes: [0x12, 0x34]), 4660),
            (FakeSMCKey(type: "ui32", bytes: [0, 1, 0x86, 0xA0]), 100_000)
        ]
        for (key, expected) in cases {
            let connection = FakeSMCConnection()
            connection.keys["F0Ac"] = key
            XCTAssertEqual(collector(with: connection).sample().metric.value?.fans.first?.rpm, expected, key.type)
        }
    }

    func testRejectsNonFiniteNegativeOutOfRangeAndUnknownRPM() {
        let invalidKeys = [Float.nan, .infinity, -.infinity, -0.01, 100_001].map(FakeSMCKey.float) + [
            FakeSMCKey(type: "sp78", bytes: [0xFF, 0xFF]),
            FakeSMCKey(type: "nope", bytes: [0, 0, 0, 0])
        ]
        for key in invalidKeys {
            let connection = FakeSMCConnection()
            connection.keys["F0Ac"] = key
            XCTAssertNotNil(collector(with: connection).sample().metric.unavailableReason, "\(key)")
        }
    }

    func testSparseFansPreservePhysicalIndexAndOnlyAttemptSentKeys() throws {
        let connection = FakeSMCConnection(fanCount: 2)
        connection.keys["F1Ac"] = .float(2200)
        let sample = collector(with: connection).sample()
        let fans = try XCTUnwrap(sample.metric.value?.fans)

        XCTAssertEqual(fans, [FanReading(index: 1, rpm: 2200, minimumRPM: nil, maximumRPM: nil)])
        XCTAssertNil(fans.first?.rangePercent)
        XCTAssertEqual(sample.diagnostics.reportedFanCount, 2)
        XCTAssertEqual(sample.diagnostics.attemptedKeys, ["FNum", "F0Ac", "F1Ac", "F1Mn", "F1Mx"])
        XCTAssertEqual(sample.diagnostics.attemptedKeys, connection.infoKeys)
    }

    func testCapsProbesAtSixteen() {
        let connection = FakeSMCConnection(fanCount: 23)
        let sample = collector(with: connection).sample()

        XCTAssertEqual(sample.diagnostics.reportedFanCount, 23)
        XCTAssertEqual(sample.diagnostics.attemptedKeys.count, 17)
        XCTAssertEqual(sample.diagnostics.attemptedKeys.last, "FFAc")
    }

    func testReopensCachedConnectionDuringSameSample() {
        let first = healthyConnection()
        let replacement = healthyConnection()
        let transport = FakeSMCTransport()
        transport.results[endpoint] = [.opened(first), .opened(replacement)]
        let collector = FanCollector(transport: transport, time: FakeTimeSource())
        XCTAssertNotNil(collector.sample().metric.value)

        first.failing = true
        let sample = collector.sample()

        XCTAssertNotNil(sample.metric.value)
        XCTAssertEqual(sample.diagnostics.attemptedKeys, ["F0Ac", "FNum", "F0Ac", "F0Mn", "F0Mx"])
        XCTAssertEqual(first.closeCount, 1)
        XCTAssertEqual(replacement.closeCount, 0)
        XCTAssertEqual(transport.services, [endpoint, endpoint])
    }

    func testFailedReopenBacksOffUsingAwakeTimeAndRecovers() {
        let time = FakeTimeSource()
        let transport = FakeSMCTransport()
        let first = healthyConnection()
        let failedReplacement = FakeSMCConnection()
        failedReplacement.failing = true
        let recovered = healthyConnection()
        transport.results[endpoint] = [.opened(first), .opened(failedReplacement), .opened(recovered), .failed(KERN_FAILURE)]
        let collector = FanCollector(transport: transport, time: time)
        XCTAssertNotNil(collector.sample().metric.value)

        first.failing = true
        XCTAssertNotNil(collector.sample().metric.unavailableReason)
        XCTAssertEqual(first.closeCount, 1)
        XCTAssertEqual(failedReplacement.closeCount, 1)
        time.wall += 120
        XCTAssertTrue(collector.sample().diagnostics.attemptedKeys.isEmpty)
        XCTAssertEqual(transport.services, [endpoint, endpoint])
        time.advance(seconds: 2)
        XCTAssertNotNil(collector.sample().metric.value)

        recovered.failing = true
        XCTAssertNotNil(collector.sample().metric.unavailableReason)
        transport.results[endpoint] = [.opened(healthyConnection())]
        time.advance(seconds: 2)
        XCTAssertNotNil(collector.sample().metric.value)
    }

    func testBackoffDoublesToSixtySecondsAndResetsOnSuccess() {
        let time = FakeTimeSource()
        let transport = FakeSMCTransport()
        let healthy = healthyConnection()
        let delays: [TimeInterval] = [2, 4, 8, 16, 32, 60, 60]
        transport.results[endpoint] = Array(repeating: .failed(KERN_FAILURE), count: delays.count) + [.opened(healthy)]
        let collector = FanCollector(transport: transport, time: time)

        var lastSample = collector.sample()
        for delay in delays {
            XCTAssertNotNil(lastSample.metric.unavailableReason)
            let previousOpens = transport.services.count
            time.advance(seconds: delay - 0.25)
            let duringBackoff = collector.sample()
            XCTAssertEqual(duringBackoff.metric.updatedAt, lastSample.metric.updatedAt)
            XCTAssertEqual(transport.services.count, previousOpens)
            time.advance(seconds: 0.25)
            lastSample = collector.sample()
            XCTAssertGreaterThan(transport.services.count, previousOpens)
        }
        XCTAssertNotNil(lastSample.metric.value)

        healthy.failing = true
        transport.results[endpoint] = [.failed(KERN_FAILURE), .opened(healthyConnection())]
        XCTAssertNotNil(collector.sample().metric.unavailableReason)
        time.advance(seconds: 2)
        XCTAssertNotNil(collector.sample().metric.value)
    }

    func testBothServicesMissingIsPermanent() {
        let time = FakeTimeSource()
        let transport = FakeSMCTransport()
        let collector = FanCollector(transport: transport, time: time)
        let unsupported = collector.sample()

        XCTAssertNotNil(unsupported.metric.unavailableReason)
        XCTAssertEqual(transport.services, [endpoint, fallback])
        transport.results[endpoint] = [.opened(healthyConnection())]
        time.advance(seconds: 120)
        XCTAssertEqual(collector.sample().metric, unsupported.metric)
        XCTAssertEqual(transport.services, [endpoint, fallback])
    }

    func testMissingServicesAfterHealthyReadBackOffAndRecover() {
        let time = FakeTimeSource()
        let transport = FakeSMCTransport()
        let first = healthyConnection()
        transport.results[endpoint] = [.opened(first)]
        let collector = FanCollector(transport: transport, time: time)
        XCTAssertNotNil(collector.sample().metric.value)

        first.failing = true
        let unavailable = collector.sample()
        XCTAssertNotNil(unavailable.metric.unavailableReason)
        XCTAssertEqual(transport.services, [endpoint, endpoint, fallback])
        time.advance(seconds: 1)
        XCTAssertEqual(collector.sample().metric, unavailable.metric)
        XCTAssertEqual(transport.services, [endpoint, endpoint, fallback])

        time.advance(seconds: 1)
        XCTAssertNotNil(collector.sample().metric.unavailableReason)
        XCTAssertEqual(transport.services, [endpoint, endpoint, fallback, endpoint, fallback])
        transport.results[endpoint] = [.opened(healthyConnection())]
        time.advance(seconds: 4)
        XCTAssertNotNil(collector.sample().metric.value)
    }

    func testZeroFanCountAfterHealthyReadBacksOffAndRecovers() {
        let time = FakeTimeSource()
        let transport = FakeSMCTransport()
        let first = healthyConnection()
        transport.results[endpoint] = [
            .opened(first), .opened(FakeSMCConnection(fanCount: 0)), .opened(FakeSMCConnection(fanCount: 0)),
            .opened(healthyConnection())
        ]
        let collector = FanCollector(transport: transport, time: time)
        XCTAssertNotNil(collector.sample().metric.value)

        // The fan count is cached, so it is read again only through a new connection.
        first.failing = true
        let unavailable = collector.sample()
        XCTAssertNotNil(unavailable.metric.unavailableReason)
        XCTAssertEqual(unavailable.diagnostics.reportedFanCount, 0)
        XCTAssertEqual(transport.services, [endpoint, endpoint])
        time.advance(seconds: 1)
        XCTAssertEqual(collector.sample().metric, unavailable.metric)
        XCTAssertEqual(transport.services, [endpoint, endpoint])

        time.advance(seconds: 1)
        XCTAssertEqual(collector.sample().diagnostics.reportedFanCount, 0)
        XCTAssertEqual(transport.services, [endpoint, endpoint, endpoint])
        time.advance(seconds: 4)
        XCTAssertNotNil(collector.sample().metric.value)
    }

    func testValidZeroFanCountIsPermanent() {
        let time = FakeTimeSource()
        let connection = FakeSMCConnection(fanCount: 0)
        let transport = FakeSMCTransport()
        transport.results[endpoint] = [.opened(connection), .opened(healthyConnection())]
        let collector = FanCollector(transport: transport, time: time)
        let unsupported = collector.sample()

        XCTAssertEqual(unsupported.diagnostics.reportedFanCount, 0)
        XCTAssertEqual(unsupported.diagnostics.attemptedKeys, ["FNum"])
        XCTAssertEqual(connection.closeCount, 1)
        time.advance(seconds: 120)
        XCTAssertEqual(collector.sample().metric, unsupported.metric)
        XCTAssertEqual(transport.services, [endpoint])
    }

    func testInvalidZeroFanCountDoesNotMarkUnsupported() {
        let time = FakeTimeSource()
        let first = FakeSMCConnection(fanCount: 0)
        first.keys["FNum"]?.readResult = 132
        let transport = FakeSMCTransport()
        transport.results[endpoint] = [.opened(first), .opened(healthyConnection())]
        let collector = FanCollector(transport: transport, time: time)

        XCTAssertNil(collector.sample().diagnostics.reportedFanCount)
        time.advance(seconds: 2)
        XCTAssertNotNil(collector.sample().metric.value)
    }

    func testSteadyStateReadsOnlySpeeds() throws {
        let connection = twoFanConnection()
        let collector = collector(with: connection)

        let first = collector.sample()
        XCTAssertEqual(connection.infoKeys.count + connection.byteKeys.count, 14)

        connection.keys["F1Ac"] = .float(3100)
        let infoCalls = connection.infoKeys.count
        let byteCalls = connection.byteKeys.count
        let second = collector.sample()

        XCTAssertEqual(connection.infoKeys.count, infoCalls)
        XCTAssertEqual(Array(connection.byteKeys.dropFirst(byteCalls)), ["F0Ac", "F1Ac"])
        XCTAssertEqual(second.diagnostics.attemptedKeys, ["F0Ac", "F1Ac"])
        XCTAssertEqual(second.diagnostics.reportedFanCount, 2)
        XCTAssertEqual(first.metric.value?.fans.map(\.rpm), [2000, 2000])
        XCTAssertEqual(try XCTUnwrap(second.metric.value).fans, [
            FanReading(index: 0, rpm: 2000, minimumRPM: 1200, maximumRPM: 5000),
            FanReading(index: 1, rpm: 3100, minimumRPM: 1200, maximumRPM: 5000)
        ])
    }

    func testReopenReadsTheMetadataAgain() {
        let first = twoFanConnection()
        let replacement = twoFanConnection()
        replacement.keys["F0Mx"] = .float(6000)
        let transport = FakeSMCTransport()
        transport.results[endpoint] = [.opened(first), .opened(replacement)]
        let collector = FanCollector(transport: transport, time: FakeTimeSource())
        _ = collector.sample()

        first.failing = true
        let sample = collector.sample()

        XCTAssertEqual(replacement.infoKeys.count + replacement.byteKeys.count, 14)
        XCTAssertEqual(sample.metric.value?.fans.first?.maximumRPM, 6000)
    }

    func testTransientBoundFailureIsRetriedOnTheNextSample() {
        for failingInfo in [true, false] {
            let connection = healthyConnection()
            connection.keys["F0Mn"] = .float(1200)
            connection.keys["F0Mx"] = .float(5000)
            if failingInfo {
                connection.keys["F0Mn"]?.infoResult = 1
            } else {
                connection.keys["F0Mn"]?.readResult = 1
            }
            let collector = collector(with: connection)
            XCTAssertNil(collector.sample().metric.value?.fans.first?.minimumRPM)

            connection.keys["F0Mn"] = .float(1200)
            let retried = collector.sample()
            XCTAssertEqual(retried.diagnostics.attemptedKeys, ["F0Ac", "F0Mn", "F0Mx"])
            XCTAssertEqual(retried.metric.value?.fans.first?.minimumRPM, 1200)
            XCTAssertEqual(collector.sample().diagnostics.attemptedKeys, ["F0Ac"])
        }
    }

    func testMissingBoundKeysAreCached() {
        let collector = collector(with: healthyConnection())

        XCTAssertEqual(collector.sample().diagnostics.attemptedKeys, ["FNum", "F0Ac", "F0Mn", "F0Mx"])
        XCTAssertEqual(collector.sample().diagnostics.attemptedKeys, ["F0Ac"])
    }

    func testFailedSpeedReadDropsOnlyThatKeyInfo() {
        let connection = twoFanConnection()
        let collector = collector(with: connection)
        _ = collector.sample()

        connection.keys["F1Ac"]?.readResult = 1
        XCTAssertEqual(collector.sample().metric.value?.fans.map(\.index), [0])

        connection.keys["F1Ac"] = .float(2000)
        let infoCalls = connection.infoKeys.count
        XCTAssertEqual(collector.sample().metric.value?.fans.map(\.index), [0, 1])
        XCTAssertEqual(Array(connection.infoKeys.dropFirst(infoCalls)), ["F1Ac"])
        XCTAssertEqual(connection.closeCount, 0)
    }

    private func twoFanConnection() -> FakeSMCConnection {
        let connection = FakeSMCConnection(fanCount: 2)
        for prefix in ["F0", "F1"] {
            connection.keys[prefix + "Ac"] = .float(2000)
            connection.keys[prefix + "Mn"] = .float(1200)
            connection.keys[prefix + "Mx"] = .float(5000)
        }
        return connection
    }

    private func collector(with connection: FakeSMCConnection) -> FanCollector {
        let transport = FakeSMCTransport()
        transport.results[endpoint] = [.opened(connection)]
        return FanCollector(transport: transport, time: FakeTimeSource())
    }

    private func healthyConnection() -> FakeSMCConnection {
        let connection = FakeSMCConnection()
        connection.keys["F0Ac"] = .float(2500)
        return connection
    }
}
