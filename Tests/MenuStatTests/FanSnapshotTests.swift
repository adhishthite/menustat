import XCTest
@testable import MenuStatCore

final class FanSnapshotTests: XCTestCase {
    func testStoppedAndMinimumAreDistinctEvenAtSameRangePosition() {
        let stopped = FanReading(index: 0, rpm: 0, minimumRPM: 1200, maximumRPM: 5200)
        let minimum = FanReading(index: 1, rpm: 1200, minimumRPM: 1200, maximumRPM: 5200)
        let spinning = FanReading(index: 2, rpm: 3200, minimumRPM: 1200, maximumRPM: 5200)

        XCTAssertEqual(stopped.activity, .stopped)
        XCTAssertEqual(minimum.activity, .atMinimum)
        XCTAssertEqual(spinning.activity, .spinning)
        XCTAssertEqual(stopped.rangePercent, 0)
        XCTAssertEqual(minimum.rangePercent, 0)
        XCTAssertEqual(spinning.rangePercent, 0.5)
        XCTAssertFalse(FanSnapshot(fans: [stopped]).isMoving)
        XCTAssertTrue(FanSnapshot(fans: [minimum]).isMoving)
        XCTAssertEqual(FanSnapshot(fans: [stopped]).statusTitle, "Off")
        XCTAssertEqual(FanSnapshot(fans: [minimum]).statusTitle, "Minimum")
    }

    func testMissingAndInvalidRangesDoNotUseFallbackRPM() {
        let missing = FanReading(index: 1, rpm: 2300, minimumRPM: 1200, maximumRPM: nil)
        let inverted = FanReading(index: 2, rpm: 2300, minimumRPM: 1200, maximumRPM: 1100)
        let negative = FanReading(index: 3, rpm: 2300, minimumRPM: -1, maximumRPM: 5200)
        let snapshot = FanSnapshot(fans: [missing, inverted, negative])

        XCTAssertNil(missing.rangePercent)
        XCTAssertNil(inverted.rangePercent)
        XCTAssertNil(negative.rangePercent)
        XCTAssertNil(snapshot.averageRangePercent)
        XCTAssertEqual(snapshot.rangeText, "--")
    }

    func testMixedRangeSummaryOnlyUsesKnownBounds() {
        let first = FanReading(index: 0, rpm: 2300, minimumRPM: nil, maximumRPM: 7000)
        let second = FanReading(index: 2, rpm: 2500, minimumRPM: 1200, maximumRPM: 6200)
        let snapshot = FanSnapshot(fans: [first, second])

        XCTAssertEqual(snapshot.averageRangePercent, 0.26)
        XCTAssertEqual(snapshot.rpmText, "2300 / 2500 RPM")
        XCTAssertEqual(snapshot.rangeText, "1200-6200 RPM")
    }
}
