import XCTest
@testable import MenuStatCore

final class RingBufferTests: XCTestCase {
    func testKeepsNewestElementsInInsertionOrderAfterWraparound() {
        var history = RingBuffer<Int>(capacity: 3)
        XCTAssertEqual(history.capacity, 3)
        XCTAssertEqual(history.count, 0)
        XCTAssertTrue(history.elements.isEmpty)
        XCTAssertNil(history.last)

        history.append(1)
        history.append(2)
        XCTAssertEqual(history.elements, [1, 2])
        XCTAssertEqual(history.last, 2)

        for number in 3...8 {
            history.append(number)
            XCTAssertEqual(history.count, 3)
            XCTAssertEqual(history.elements, [number - 2, number - 1, number])
            XCTAssertEqual(history.last, number)
        }
    }

    func testCapacityZeroDiscardsElements() {
        var history = RingBuffer<Int>(capacity: 0)
        history.append(1)

        XCTAssertEqual(history.capacity, 0)
        XCTAssertEqual(history.count, 0)
        XCTAssertTrue(history.elements.isEmpty)
        XCTAssertNil(history.last)
    }

    func testCapacityOneAlwaysStoresMostRecentElement() {
        var history = RingBuffer<String>(capacity: 1)
        history.append("first")
        history.append("latest")

        XCTAssertEqual(history.capacity, 1)
        XCTAssertEqual(history.count, 1)
        XCTAssertEqual(history.elements, ["latest"])
        XCTAssertEqual(history.last, "latest")
    }
}
