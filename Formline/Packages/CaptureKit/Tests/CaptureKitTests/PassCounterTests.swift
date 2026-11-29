import Core
import XCTest
@testable import CaptureKit

/// Counting the runner's passes through the picture, so an outdoor recording can stop by itself.
final class PassCounterTests: XCTestCase {
    private let width = 1920.0

    func testNamedConstants() {
        XCTAssertEqual(PassCounter.defaultExitGapSeconds, 0.4)
        XCTAssertEqual(PassCounter.defaultMinimumTravelShare, 0.4)
    }

    /// A pass: seen, travels at least 40 % of the width, then gone for 0.4 s.
    func testARunThroughThePictureCountsOnceWhenTheRunnerHasGone() {
        var counter = PassCounter()
        var time = 0.0
        var completions = 0
        for step in 0...30 {
            time = Double(step) * 0.1
            if counter.update(runnerX: Double(step) * 64, frameWidth: width, at: time) { completions += 1 }
        }
        XCTAssertEqual(completions, 0, "still in view")
        XCTAssertFalse(counter.update(runnerX: nil, frameWidth: width, at: time + 0.3), "gone for 0.3 s: not yet")
        XCTAssertTrue(counter.update(runnerX: nil, frameWidth: width, at: time + 0.4))
        XCTAssertFalse(counter.update(runnerX: nil, frameWidth: width, at: time + 0.5), "counted once")
        XCTAssertEqual(counter.completedPasses, 1)
    }

    func testSomeoneLeaningIntoTheEdgeIsNotAPass() {
        var counter = PassCounter()
        for step in 0..<10 { _ = counter.update(runnerX: 100 + Double(step) * 20, frameWidth: width, at: Double(step) * 0.1) }
        XCTAssertFalse(counter.update(runnerX: nil, frameWidth: width, at: 2))
        XCTAssertEqual(counter.completedPasses, 0)
        // Exactly 40 % of the width is enough.
        _ = counter.update(runnerX: 0, frameWidth: width, at: 3)
        _ = counter.update(runnerX: 0.4 * width, frameWidth: width, at: 3.5)
        XCTAssertTrue(counter.update(runnerX: nil, frameWidth: width, at: 4))
    }

    func testAFlickerOfTheDetectorDoesNotSplitAPass() {
        var counter = PassCounter()
        _ = counter.update(runnerX: 100, frameWidth: width, at: 0)
        XCTAssertFalse(counter.update(runnerX: nil, frameWidth: width, at: 0.2), "a short dropout")
        _ = counter.update(runnerX: 1800, frameWidth: width, at: 0.3)
        XCTAssertTrue(counter.update(runnerX: nil, frameWidth: width, at: 0.7))
        XCTAssertEqual(counter.completedPasses, 1)
    }

    func testOutAndBackCountsTwoAndResetForgets() {
        var counter = PassCounter()
        _ = counter.update(runnerX: 0, frameWidth: width, at: 0)
        _ = counter.update(runnerX: 1900, frameWidth: width, at: 3)
        XCTAssertTrue(counter.update(runnerX: nil, frameWidth: width, at: 3.5))
        _ = counter.update(runnerX: 1900, frameWidth: width, at: 5)
        _ = counter.update(runnerX: 0, frameWidth: width, at: 8)
        XCTAssertTrue(counter.update(runnerX: nil, frameWidth: width, at: 8.5))
        XCTAssertEqual(counter.completedPasses, 2)
        counter.reset()
        XCTAssertEqual(counter.completedPasses, 0)
        XCTAssertFalse(counter.update(runnerX: nil, frameWidth: width, at: 9))
    }
}
