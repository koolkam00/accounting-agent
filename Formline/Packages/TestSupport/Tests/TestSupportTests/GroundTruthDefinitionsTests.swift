import Core
import XCTest
@testable import TestSupport

/// The spec §4.2 definitions, checked on hand-computed geometry (model frame: x forward, y up).
final class GroundTruthDefinitionsTests: XCTestCase {
    /// S1: "count(IC) ÷ (t_lastIC − t_firstIC) × 60" — counted as intervals between contacts.
    func testCadenceCountsIntervalsBetweenContacts() {
        // 7 contacts 0.35 s apart = 6 steps in 2.1 s → 171.43 spm (not 7 ÷ 2.1 × 60 = 200).
        let times = (0..<7).map { 1 + 0.35 * Double($0) }
        XCTAssertEqual(GroundTruthDefinitions.cadenceSPM(initialContactTimesPerPass: [times]) ?? 0, 60 / 0.35, accuracy: 1e-9)
        // Passes are pooled; the gap between passes is not a step.
        let second = (0..<5).map { 20 + 0.35 * Double($0) }
        XCTAssertEqual(GroundTruthDefinitions.cadenceSPM(initialContactTimesPerPass: [times, second]) ?? 0, 60 / 0.35, accuracy: 1e-9)
        XCTAssertNil(GroundTruthDefinitions.cadenceSPM(initialContactTimesPerPass: [[1.0]]))
        XCTAssertNil(GroundTruthDefinitions.cadenceSPM(initialContactTimesPerPass: []))
    }

    /// S2: "x(heel) − x(hipMid) at IC, along travel", then %LL.
    func testFootLandingDistance() {
        let distance = GroundTruthDefinitions.footLandingDistanceMeters(heel: Vector2(x: 5.2, y: 0), hipMid: Vector2(x: 5.0, y: 0.9))
        XCTAssertEqual(distance, 0.2, accuracy: 1e-12)
        XCTAssertEqual(GroundTruthDefinitions.percentOfLegLength(meters: distance, legLengthMeters: 0.8), 25, accuracy: 1e-9)
        XCTAssertLessThan(GroundTruthDefinitions.footLandingDistanceMeters(heel: Vector2(x: 4.9, y: 0), hipMid: Vector2(x: 5.0, y: 0.9)), 0)
    }

    /// S3: "knee→ankle vs gravity; + = ankle ahead".
    func testShankAngleIsPositiveWhenTheAnkleIsAhead() {
        XCTAssertEqual(GroundTruthDefinitions.shankAngleDegrees(knee: Vector2(x: 0, y: 0.5), ankle: Vector2(x: 0.05, y: 0.0)),
                       atan(0.1) * 180 / .pi, accuracy: 1e-9)
        XCTAssertLessThan(GroundTruthDefinitions.shankAngleDegrees(knee: Vector2(x: 0, y: 0.5), ankle: Vector2(x: -0.05, y: 0)), 0)
        XCTAssertEqual(GroundTruthDefinitions.shankAngleDegrees(knee: Vector2(x: 1, y: 0.5), ankle: Vector2(x: 1, y: 0)), 0, accuracy: 1e-12)
    }

    /// S4: "180° − ∠(hip, knee, ankle)".
    func testKneeFlexionIsZeroForAStraightLegAndNinetyForARightAngle() {
        XCTAssertEqual(GroundTruthDefinitions.kneeFlexionDegrees(hip: Vector2(x: 0, y: 1), knee: Vector2(x: 0, y: 0.5), ankle: Vector2(x: 0, y: 0)), 0, accuracy: 1e-9)
        XCTAssertEqual(GroundTruthDefinitions.kneeFlexionDegrees(hip: Vector2(x: 0, y: 1), knee: Vector2(x: 0, y: 0.5), ankle: Vector2(x: -0.5, y: 0.5)), 90, accuracy: 1e-9)
    }

    /// S6: "hipMid→shoulderMid vs gravity; + = forward".
    func testTrunkLeanIsPositiveForward() {
        XCTAssertEqual(GroundTruthDefinitions.trunkLeanDegrees(hipMid: Vector2(x: 0, y: 1), shoulderMid: Vector2(x: 0.1, y: 1.5)), atan(0.2) * 180 / .pi, accuracy: 1e-9)
        XCTAssertLessThan(GroundTruthDefinitions.trunkLeanDegrees(hipMid: Vector2(x: 0, y: 1), shoulderMid: Vector2(x: -0.1, y: 1.5)), 0)
    }

    /// S7: "per-step hipMid peak-to-trough"; "ratio = VO ÷ step length × 100".
    func testVerticalOscillationAndRatio() {
        XCTAssertEqual(GroundTruthDefinitions.verticalOscillation(highestHipMid: 0.95, lowestHipMid: 0.87), 0.08, accuracy: 1e-12)
        XCTAssertEqual(GroundTruthDefinitions.verticalRatioPercent(verticalOscillationCm: 8, stepLengthCm: 116), 8.0 / 116 * 100, accuracy: 1e-12)
    }

    /// S8: "TO − IC; stance ÷ stride time".
    func testContactTimeAndDutyFactor() {
        XCTAssertEqual(GroundTruthDefinitions.groundContactTimeMs(initialContact: 1.2, toeOff: 1.45), 250, accuracy: 1e-9)
        XCTAssertEqual(GroundTruthDefinitions.dutyFactorPercent(contactSeconds: 0.25, strideSeconds: 0.7), 250.0 / 7, accuracy: 1e-9)
    }

    /// S9: "heel→toe vs the ground line at IC, minus the standing angle. RFS > 8°, MFS −1.6…8°, FFS < −1.6°".
    func testFootStrikeAngleAndPatternThresholds() {
        let heelFirst = GroundTruthDefinitions.footAngleDegrees(heel: Vector2(x: 0, y: 0), bigToe: Vector2(x: 0.25, y: 0.25 * tan(10 * .pi / 180)))
        XCTAssertEqual(heelFirst, 10, accuracy: 1e-9, "toe above heel is positive")
        XCTAssertEqual(GroundTruthDefinitions.footAngleDegrees(heel: Vector2(x: 0, y: 0.05), bigToe: Vector2(x: 0.25, y: 0)), -atan(0.2) * 180 / .pi, accuracy: 1e-9)
        XCTAssertEqual(GroundTruthDefinitions.footStrikeAngleDegrees(angleAtContact: 10, standingAngle: -3), 13)
        XCTAssertEqual(GroundTruthDefinitions.footStrikePattern(strikeAngleDegrees: 8.01), .rearfoot)
        XCTAssertEqual(GroundTruthDefinitions.footStrikePattern(strikeAngleDegrees: 8), .midfoot)
        XCTAssertEqual(GroundTruthDefinitions.footStrikePattern(strikeAngleDegrees: 0), .midfoot)
        XCTAssertEqual(GroundTruthDefinitions.footStrikePattern(strikeAngleDegrees: -1.6), .midfoot)
        XCTAssertEqual(GroundTruthDefinitions.footStrikePattern(strikeAngleDegrees: -1.61), .forefoot)
    }

    /// S11: "hipMid travel ÷ time"; "Step length = speed ÷ (cadence/60)".
    func testSpeedAndStepLength() {
        XCTAssertEqual(GroundTruthDefinitions.speedMetersPerSecond(hipMidTravelMeters: 9.9, seconds: 3), 3.3, accuracy: 1e-12)
        XCTAssertEqual(GroundTruthDefinitions.stepLengthCm(speedMetersPerSecond: 3.3, cadenceSPM: 170), 3.3 / (170.0 / 60) * 100, accuracy: 1e-9)
    }

    // MARK: Search helpers

    func testContinuousSearchFindsExtremesBetweenSamples() {
        let peak = ContinuousSearch.maximum(over: 0...3, samples: 7) { -pow($0 - 1.2345, 2) + 5 }
        XCTAssertEqual(peak.time, 1.2345, accuracy: 1e-6)
        XCTAssertEqual(peak.value, 5, accuracy: 1e-10)
        let trough = ContinuousSearch.minimum(over: 0...3, samples: 7) { pow($0 - 2.71, 2) - 1 }
        XCTAssertEqual(trough.time, 2.71, accuracy: 1e-6)
        XCTAssertEqual(trough.value, -1, accuracy: 1e-10)
        // A maximum at the edge of the interval is found too.
        XCTAssertEqual(ContinuousSearch.maximum(over: 0...2, samples: 10) { $0 }.value, 2, accuracy: 1e-9)
        XCTAssertEqual(ContinuousSearch.mean(over: 0...Double.pi, intervals: 200) { sin($0) }, 2 / Double.pi, accuracy: 1e-8)
        XCTAssertEqual(ContinuousSearch.mean(over: 1...1, intervals: 10) { $0 * 3 }, 3)
    }
}
