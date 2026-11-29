@testable import Analytics
import XCTest

final class BoundedRingTests: XCTestCase {
    func testStartsEmpty() {
        let ring = BoundedRing<Int>(capacity: 4)
        XCTAssertEqual(ring.capacity, 4)
        XCTAssertEqual(ring.count, 0)
        XCTAssertTrue(ring.isEmpty)
        XCTAssertEqual(ring.elements, [])
    }

    func testBelowCapacityKeepsEverythingInOrder() {
        var ring = BoundedRing<Int>(capacity: 4)
        for value in [10, 20, 30] {
            ring.append(value)
        }
        XCTAssertEqual(ring.elements, [10, 20, 30])
        XCTAssertEqual(ring.count, 3)
        XCTAssertFalse(ring.isEmpty)
    }

    func testAtCapacityTheOldestIsForgottenAndOrderIsOldestFirst() {
        var ring = BoundedRing<Int>(capacity: 4)
        for value in 1...4 {
            ring.append(value)
        }
        XCTAssertEqual(ring.elements, [1, 2, 3, 4])
        ring.append(5)
        XCTAssertEqual(ring.elements, [2, 3, 4, 5])
        ring.append(6)
        ring.append(7)
        XCTAssertEqual(ring.elements, [4, 5, 6, 7])
    }

    func testCountNeverExceedsCapacityAndContentsAreAlwaysTheNewest() {
        for capacity in [1, 2, 3, 7, 16] {
            var ring = BoundedRing<Int>(capacity: capacity)
            for value in 0..<(capacity * 3 + 2) {
                ring.append(value)
                XCTAssertLessThanOrEqual(ring.count, capacity)
                let expected = Array(max(0, value + 1 - capacity)...value)
                XCTAssertEqual(ring.elements, expected, "capacity \(capacity) after appending \(value)")
            }
            XCTAssertEqual(ring.count, capacity)
        }
    }

    func testCapacityBelowOneCountsAsOne() {
        for requested in [0, -1, Int.min] {
            var ring = BoundedRing<String>(capacity: requested)
            XCTAssertEqual(ring.capacity, 1)
            ring.append("a")
            ring.append("b")
            XCTAssertEqual(ring.elements, ["b"])
        }
    }

    func testRemoveAllEmptiesTheRingAndItCanBeUsedAgain() {
        var ring = BoundedRing<Int>(capacity: 3)
        for value in 1...5 {
            ring.append(value)
        }
        ring.removeAll()
        XCTAssertTrue(ring.isEmpty)
        XCTAssertEqual(ring.elements, [])
        for value in 6...9 {
            ring.append(value)
        }
        XCTAssertEqual(ring.elements, [7, 8, 9])
    }
}
