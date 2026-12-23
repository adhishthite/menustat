import Darwin
import XCTest
@testable import MenuStatCore

final class MachTimebaseTests: XCTestCase {
    private let appleSilicon = MachTimebase(numer: 125, denom: 3)

    func testScalesAppleSiliconTicks() {
        XCTAssertEqual(appleSilicon.nanoseconds(fromTicks: 24_000_000), 1_000_000_000)
    }

    func testIdentityTimebaseKeepsTheFullRange() {
        XCTAssertEqual(MachTimebase(numer: 1, denom: 1).nanoseconds(fromTicks: .max), .max)
    }

    func testIntermediateProductMayExceed64Bits() {
        XCTAssertEqual(appleSilicon.nanoseconds(fromTicks: 300_000_000_000_000_000), 12_500_000_000_000_000_000)
    }

    func testResultAboveUInt64Clamps() {
        XCTAssertEqual(appleSilicon.nanoseconds(fromTicks: .max), .max)
    }

    func testZeroDenominatorDoesNotTrap() {
        XCTAssertEqual(MachTimebase(numer: 125, denom: 0).nanoseconds(fromTicks: 1000), 0)
    }

    /// Process start times are compared with `uptimeNanoseconds`, so both need one epoch.
    func testLiveUptimeSharesTheMachAbsoluteTimeEpoch() {
        let time = LiveTimeSource()
        let fromTicks = time.timebase.nanoseconds(fromTicks: mach_absolute_time())
        let uptime = time.uptimeNanoseconds()

        XCTAssertEqual(Double(uptime), Double(fromTicks), accuracy: 1_000_000_000)
    }
}
