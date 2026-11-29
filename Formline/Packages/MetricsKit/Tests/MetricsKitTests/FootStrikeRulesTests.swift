import Core
import Foundation
import TestSupport
import XCTest
@testable import MetricsKit

/// S9: "heel→toe vs the ground line at IC, minus the standing angle … No pattern is correct. Status always
/// typical. Never recommend switching. medium at ≥ 120 fps; else notReported."
final class FootStrikeRulesTests: XCTestCase {
    private var catalog: BandsCatalog!

    override func setUpWithError() throws {
        catalog = try Fixtures.catalog()
    }

    private func typical(fps: Double = 240, seconds: Double = 6, foot: Bool = true) -> SyntheticRunnerConfig {
        var config = SyntheticRunnerConfig.typical.clip(fps: fps, seconds: seconds)
        config.includeFootKeypoints = foot
        return config
    }

    /// "S9 needs foot keypoints AND ≥ 120 fps, else notReported."
    func testFootStrikeNeedsFootKeypointsAndFrameRate() throws {
        for fps in [120.0, 240] {
            let scenario = try Scenario(typical(fps: fps), catalog: catalog)
            XCTAssertNotNil(scenario.number(.footStrikeAngle), "\(fps)")
            XCTAssertEqual(scenario.tier(.footStrikeAngle), .medium, "medium at ≥ 120 fps")
        }
        for fps in [60.0, 30] {
            let scenario = try Scenario(typical(fps: fps), catalog: catalog)
            XCTAssertNil(scenario.number(.footStrikeAngle), "\(fps)")
            XCTAssertEqual(scenario.tier(.footStrikeAngle), .notReported)
            XCTAssertTrue(scenario.reasons(.footStrikeAngle).contains(.lowFps))
        }
        let noFoot = try Scenario(typical(fps: 240, foot: false), catalog: catalog)
        XCTAssertEqual(noFoot.tier(.footStrikeAngle), .notReported)
    }

    /// "pattern RFS > 8°, MFS −1.6…8°, FFS < −1.6°; status is always typical."
    func testFootStrikePatternIsDescriptiveAndAlwaysTypical() throws {
        var midfoot = SyntheticRunnerConfig.typical.clip(fps: 240)
        midfoot.footStrikeAngleDegrees = 3
        let cases: [(SyntheticRunnerConfig, FootStrikePattern)] = [
            (SyntheticRunnerConfig.typical.clip(fps: 240), .rearfoot),
            (SyntheticRunnerConfig.overstrider.clip(fps: 240), .rearfoot),
            (midfoot, .midfoot),
            (SyntheticRunnerConfig.forefoot.clip(fps: 240), .forefoot),
        ]
        for (config, pattern) in cases {
            let scenario = try Scenario(config, catalog: catalog)
            XCTAssertEqual(scenario.run.truth.footStrikePattern, pattern)
            let strike = try XCTUnwrap(scenario.value(.footStrikeAngle))
            XCTAssertTrue(strike.annotations.contains(.footStrike(pattern)), "\(strike.annotations)")
            XCTAssertEqual(strike.status, .typical, "no pattern is correct: the status is always typical")
            XCTAssertEqual(strike.distanceOutside, 0)
            XCTAssertNil(strike.band, "there is no band to be outside of")
        }
    }

    /// "subtract the standing foot angle from calibration."
    func testFootStrikeSubtractsTheStandingAngle() throws {
        var config = SyntheticRunnerConfig.typical.clip(fps: 240)
        config.heelKeypointLiftMeters = 0.03
        let scenario = try Scenario(config, catalog: catalog)
        let standing = try XCTUnwrap(scenario.run.capture.calibration?.standingFootAngleRightDegrees)
        XCTAssertGreaterThan(abs(standing), 3, "a lifted heel keypoint gives a standing angle worth subtracting")
        XCTAssertLessThan(abs(try XCTUnwrap(scenario.error(.footStrikeAngle))), 1.5)
        XCTAssertEqual(scenario.tier(.footStrikeAngle), .medium)

        // Without the calibration nothing can be subtracted: the value is off by the standing angle, and says so.
        let uncalibrated = try Scenario(config, catalog: catalog) { $0.capture.calibration = nil }
        let raw = try XCTUnwrap(uncalibrated.value(.footStrikeAngle))
        XCTAssertEqual(try XCTUnwrap(raw.value) - (try XCTUnwrap(scenario.number(.footStrikeAngle))), standing, accuracy: 0.01)
        XCTAssertEqual(raw.confidence.tier, .low)
        XCTAssertTrue(raw.confidence.reasons.contains(.noStandingCalibration))
        XCTAssertEqual(raw.status, .notMeasured)
        XCTAssertFalse(raw.annotations.contains { if case .footStrike = $0 { true } else { false } }, "no pattern is named at low confidence")
    }
}
