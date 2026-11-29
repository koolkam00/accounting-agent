import XCTest
@testable import Core

final class CoreSmokeTests: XCTestCase {
    func testConfidenceTierThresholds() {
        XCTAssertEqual(ConfidenceTier(score: 0.75), .high)
        XCTAssertEqual(ConfidenceTier(score: 0.749), .medium)
        XCTAssertEqual(ConfidenceTier(score: 0.5), .medium)
        XCTAssertEqual(ConfidenceTier(score: 0.3), .low)
        XCTAssertEqual(ConfidenceTier(score: 0.29), .notReported)
        XCTAssertTrue(ConfidenceTier.low < .medium)
    }

    func testConfidenceScoreFormula() {
        let c = ConfidenceComponents(keypoints: 1, steps: 0.5, capture: 1, consistency: 1)
        XCTAssertEqual(c.score, 0.4 * 0.5 + 0.6 * 0.875, accuracy: 1e-12)
    }

    func testPostMVPFlagsDefaultOff() {
        for flag in FeatureFlag.allCases where flag.release != .mvp {
            XCTAssertFalse(FeatureFlags.defaults.isEnabled(flag), "\(flag) must default to off")
        }
        XCTAssertFalse(FeatureFlags.defaults.isEnabled(.iCloudSessionSync))
    }

    func testPoseFrameRoundTripsAsJSONObject() throws {
        let frame = PoseFrame(index: 3, timestamp: 0.05, joints: [.leftHip: Keypoint(x: 1, y: 2, confidence: 0.9)])
        let data = try JSONEncoder().encode(frame)
        XCTAssertTrue(String(decoding: data, as: UTF8.self).contains("\"leftHip\""))
        XCTAssertEqual(try JSONDecoder().decode(PoseFrame.self, from: data), frame)
    }

    func testLegLengthDefaultsToHeightRatio() {
        XCTAssertEqual(RunnerProfile(heightCm: 170).legLengthCm ?? 0, 90.1, accuracy: 1e-9)
        XCTAssertEqual(RunnerProfile(heightCm: 170, legLengthCmOverride: 95).legLengthCm, 95)
        XCTAssertNil(RunnerProfile().legLengthCm)
    }

    func testCopySafetyFlagsBannedTermsButNotLookalikes() {
        XCTAssertFalse(CopySafety.isClean("This will diagnose your knee."))
        XCTAssertFalse(CopySafety.isClean("Overstriding causes pain."))
        XCTAssertFalse(CopySafety.isClean("A healthy cadence"))
        XCTAssertTrue(CopySafety.isClean("Typical for runners at your pace on a treadmill. Associated with lower knee load. Reads from Apple Health."))
    }

    func testFocusExclusions() {
        XCTAssertTrue(MetricID.footStrikeAngle.isExcludedFromFocus)
        XCTAssertTrue(MetricID.speed.isExcludedFromFocus)
        XCTAssertTrue(MetricID.stepLength.isExcludedFromFocus)
        XCTAssertTrue(MetricID.neckFlexion.isExcludedFromFocus)
        XCTAssertFalse(MetricID.elbowRange.isExcludedFromFocus)
        XCTAssertFalse(MetricID.cadence.isExcludedFromFocus)
    }

    func testMetricCatalogCodes() {
        XCTAssertEqual(MetricID.verticalRatio.catalogCode, "S7")
        XCTAssertEqual(MetricID.pelvicDropLeft.view, .rear)
        XCTAssertNil(MetricID.watchCadence.view)
        XCTAssertEqual(Set(MetricID.mvpSideMetrics.map(\.catalogCode)), ["S1", "S2", "S3", "S4", "S5", "S6", "S7", "S8", "S9", "S11"])
    }
}
