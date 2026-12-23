import XCTest
@testable import MenuStatCore

final class FormattingTests: XCTestCase {
    func testPercentStringRoundsToInteger() {
        XCTAssertEqual(0.0.percentString, "0%")
        XCTAssertEqual(0.504.percentString, "50%")
        XCTAssertEqual(0.506.percentString, "51%")
        XCTAssertEqual(1.0.percentString, "100%")
    }

    func testFormattedBytesUsesMemoryStyle() {
        let oneGB: UInt64 = 1_073_741_824
        XCTAssertTrue(oneGB.formattedBytes.contains("GB"))
    }

    func testUptimeShortString() {
        XCTAssertEqual(TimeInterval(59).uptimeShortString, "1m")
        XCTAssertEqual(TimeInterval(3899).uptimeShortString, "1h 04m")
        XCTAssertEqual(TimeInterval(183_600).uptimeShortString, "2d 03h")
    }

    func testUptimeDetailString() {
        XCTAssertEqual(TimeInterval(60).uptimeDetailString, "1m")
        XCTAssertEqual(TimeInterval(7500).uptimeDetailString, "2h 05m")
        XCTAssertEqual(TimeInterval(183_900).uptimeDetailString, "2d 3h 05m")
        XCTAssertEqual(TimeInterval.infinity.uptimeDetailString, "--")
    }

    func testMetricDisplayDistinguishesWarmingUnavailableAndMeasuredZero() {
        let warming = Metric<Double>.notSampled
        let unavailable = Metric<Double>(.unavailable(reason: "Read failed."), updatedAt: nil)
        let zero = Metric<Double>(.available(0), updatedAt: nil)

        XCTAssertEqual(warming.displayValue(\.percentString), "Warming up")
        XCTAssertEqual(unavailable.displayValue(\.percentString), "--")
        XCTAssertEqual(zero.displayValue(\.percentString), "0%")
        XCTAssertEqual(zero.displayValue { _ in nil }, "--")
    }

    func testPressureDisplayLevelsAreSequential() {
        XCTAssertEqual(MemoryPressure.allCases.map(\.level), [1, 2, 3])
        XCTAssertEqual(MemoryPressure.allCases.map(\.title), ["Normal", "Warning", "Critical"])
    }
}
