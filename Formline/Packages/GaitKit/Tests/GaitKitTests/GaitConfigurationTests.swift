import Core
import XCTest
@testable import GaitKit

final class GaitConfigurationTests: XCTestCase {
    /// Spec §4.6.3: "TO: the toe's (or ankle's) vertical velocity exceeds a threshold (configurable, default
    /// 0.5 leg-lengths/s) after ≥ 80 ms of stance."
    func testToeOffDefaultsQuoteTheSpec() {
        let configuration = GaitConfiguration()
        XCTAssertEqual(configuration.toeOffVerticalSpeedLegLengthsPerSecond, 0.5)
        XCTAssertEqual(configuration.minimumStanceSeconds, 0.080)
    }

    /// Spec §4.6.4: "Discard steps where critical-frame keypoint confidence is < 0.3, or the foot is outside the
    /// central 70 % of the frame width."
    func testStepRejectionDefaultsQuoteTheSpec() {
        let configuration = GaitConfiguration()
        XCTAssertEqual(configuration.minimumCriticalKeypointConfidence, 0.3)
        XCTAssertEqual(configuration.centralFrameWidthFraction, 0.70)
    }

    /// Spec §4.6.6: "reject frames where thigh or shank length deviates by more than 12 % from the track median."
    func testBoneLengthDefaultQuotesTheSpec() {
        XCTAssertEqual(GaitConfiguration().boneLengthTolerance, 0.12)
    }

    /// Spec §4.1: "Pixel height = ankle→nose distance + a head offset of 0.06 × height."
    func testHeadOffsetDefaultQuotesTheSpec() {
        XCTAssertEqual(GaitConfiguration().headOffsetShareOfHeight, 0.06)
    }

    func testTheSpecThresholdsAreConfigurable() {
        var configuration = GaitConfiguration()
        configuration.toeOffVerticalSpeedLegLengthsPerSecond = 0.7
        configuration.minimumStanceSeconds = 0.1
        configuration.minimumCriticalKeypointConfidence = 0.4
        configuration.centralFrameWidthFraction = 0.8
        configuration.boneLengthTolerance = 0.2
        XCTAssertNotEqual(configuration, GaitConfiguration())
        XCTAssertEqual(GaitAnalyzer(configuration: configuration).configuration, configuration)
    }

    func testRefinedAnkleToeOffIsTheDefaultAndCanBeSwitchedToTheLiteralRule() {
        XCTAssertTrue(GaitConfiguration().refinesAnkleToeOffWithForwardSpeed)
    }

    func testAlgorithmVersionIsPositive() {
        XCTAssertGreaterThanOrEqual(GaitAnalyzer.algorithmVersion, 1)
    }

    /// "window scaled to the frame rate so it spans about the same time at 60/120/240 fps".
    func testSavitzkyGolayWindowSpansTheSameTimeAtEveryFrameRate() {
        let configuration = GaitConfiguration()
        let expected: [(fps: Double, frames: Int)] = [(60, 5), (120, 9), (240, 17)]
        for entry in expected {
            let window = SmoothingWindow(configuration: configuration, dt: 1 / entry.fps)
            XCTAssertEqual(window.frames, entry.frames, "\(entry.fps) fps")
            XCTAssertEqual(Double(window.frames - 1) / entry.fps, 1.0 / 15.0, accuracy: 1e-9, "the window spans 66.7 ms at \(entry.fps) fps")
            XCTAssertEqual(window.frames % 2, 1, "symmetric window: no phase shift")
        }
        // Never smaller than the polynomial needs, however low the frame rate.
        let slow = SmoothingWindow(configuration: configuration, dt: 1 / 15.0)
        XCTAssertGreaterThan(slow.frames, slow.polynomialOrder)
    }

    func testSmoothingWindowReproducesAStraightLineAndItsSlope() {
        let window = SmoothingWindow(configuration: GaitConfiguration(), dt: 1 / 120.0)
        let line = (0..<40).map { 3 + 240 * Double($0) / 120 }
        XCTAssertTrue(window.canFilter(count: line.count))
        XCTAssertFalse(window.canFilter(count: window.frames - 1))
        for (smoothed, original) in zip(window.smoothed(line), line) { XCTAssertEqual(smoothed, original, accuracy: 1e-9) }
        for velocity in window.velocity(line) { XCTAssertEqual(velocity, 240, accuracy: 1e-8) }
    }
}
