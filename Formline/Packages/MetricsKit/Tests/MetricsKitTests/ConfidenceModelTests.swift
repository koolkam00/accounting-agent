import Core
import Foundation
import TestSupport
import XCTest
@testable import MetricsKit

/// Spec §4.7.
final class ConfidenceModelTests: XCTestCase {
    private var model: ConfidenceModel!

    override func setUpWithError() throws {
        model = ConfidenceModel(bands: try Fixtures.catalog())
    }

    /// Ideal conditions: side view, treadmill, 240 fps, perfect capture, FootPose available.
    private func conditions(view: CameraView = .side, environment: CaptureEnvironment = .treadmill, fps: FPSTier = .fps240,
                            quality: CaptureQuality = CaptureQuality(perpendicularity: 1, frameRate: 1, runnerSize: 1, steadiness: 1),
                            imported: Bool = false, gravity: Bool = true, foot: Bool = true, scaleUncertain: Bool = false,
                            bothDirections: Bool = false, speed: Double? = 3.3) -> MeasurementConditions {
        MeasurementConditions(view: view, environment: environment, fpsTier: fps, captureQuality: quality, isImported: imported,
                              hasMeasuredGravity: gravity, footModelAvailable: foot, scaleIsUncertain: scaleUncertain,
                              hasBothDirections: bothDirections, speedMetersPerSecond: speed)
    }

    /// Strong evidence: confident keypoints, plenty of identical steps.
    private func evidence(keypoints: Double = 0.95, steps: Int = 12, values: [Double]? = nil, hip: Double? = nil, shoulder: Double? = nil,
                          usesScale: Bool = true, standing: Bool = true) -> MetricEvidence {
        MetricEvidence(keypointConfidence: keypoints, validSteps: steps, stepValues: values ?? [Double](repeating: 10, count: steps),
                       hipConfidence: hip, shoulderConfidence: shoulder, usesScale: usesScale, hasStandingReference: standing)
    }

    // MARK: - Formula and tiers

    /// "score = 0.4·min(a,b,c,d) + 0.6·mean(a,b,c,d)".
    func testScoreFormula() {
        let terms = ConfidenceComponents(keypoints: 0.9, steps: 0.5, capture: 0.8, consistency: 1.0)
        XCTAssertEqual(terms.score, 0.4 * 0.5 + 0.6 * (0.9 + 0.5 + 0.8 + 1.0) / 4, accuracy: 1e-12)
        // Terms are clamped to 0…1.
        XCTAssertEqual(ConfidenceComponents(keypoints: 2, steps: -1, capture: 1, consistency: 1).score, 0.4 * 0 + 0.6 * 0.75, accuracy: 1e-12)
        // The model feeds the formula: (a) keypoints, (b) steps ÷ required, (c) capture quality, (d) consistency.
        let quality = CaptureQuality(perpendicularity: 0.9, frameRate: 0.85, runnerSize: 0.8, steadiness: 1)
        let assessed = model.assess(.kneeFlexionAtIC, evidence: evidence(keypoints: 0.7, steps: 2, values: [14, 14]),
                                    conditions: conditions(quality: quality))
        let expected = ConfidenceComponents(keypoints: 0.7, steps: 0.5, capture: quality.score, consistency: 1)
        XCTAssertEqual(assessed.components, expected)
        XCTAssertEqual(assessed.score, expected.score, accuracy: 1e-12)
    }

    /// "Tiers: ≥ 0.75 high, ≥ 0.5 medium, ≥ 0.3 low, otherwise notReported" — at the exact thresholds.
    func testTierThresholds() {
        XCTAssertEqual(ConfidenceTier(score: 0.75), .high)
        XCTAssertEqual(ConfidenceTier(score: 0.7499999), .medium)
        XCTAssertEqual(ConfidenceTier(score: 0.5), .medium)
        XCTAssertEqual(ConfidenceTier(score: 0.4999999), .low)
        XCTAssertEqual(ConfidenceTier(score: 0.3), .low)
        XCTAssertEqual(ConfidenceTier(score: 0.2999999), .notReported)
        // Through the model: all four terms equal → the score is that value. S4 allows every tier.
        for (level, tier) in [(0.75, ConfidenceTier.high), (0.74, .medium), (0.5, .medium), (0.49, .low), (0.3, .low), (0.29, .notReported)] {
            let quality = CaptureQuality(perpendicularity: level, frameRate: level, runnerSize: level, steadiness: level)
            let assessed = model.assess(.kneeFlexionAtIC,
                                        evidence: MetricEvidence(keypointConfidence: level, validSteps: 4, consistencyOverride: level, stepsOverride: level),
                                        conditions: conditions(quality: quality))
            XCTAssertEqual(assessed.score, level, accuracy: 1e-12)
            XCTAssertEqual(assessed.uncappedTier, tier, "\(level)")
            XCTAssertEqual(assessed.tier, tier, "\(level)")
        }
    }

    /// (b) "valid steps ÷ required steps (S1: 6; angle metrics: 4), capped at 1".
    func testStepsTerm() {
        XCTAssertEqual(ConfidenceModel.stepsTerm(validSteps: 3, requiredSteps: 6), 0.5)
        XCTAssertEqual(ConfidenceModel.stepsTerm(validSteps: 6, requiredSteps: 6), 1)
        XCTAssertEqual(ConfidenceModel.stepsTerm(validSteps: 40, requiredSteps: 6), 1)
        XCTAssertEqual(ConfidenceModel.stepsTerm(validSteps: 0, requiredSteps: 4), 0)
        XCTAssertEqual(model.components(for: .cadence, evidence: evidence(steps: 3), conditions: conditions()).steps, 0.5)
        XCTAssertEqual(model.components(for: .shankAngleAtIC, evidence: evidence(steps: 3), conditions: conditions()).steps, 0.75)
    }

    /// (d) "1 − normalised between-step variability", normalised by the band width so that angles with a mean near
    /// zero do not explode.
    func testConsistencyTermIsNormalisedByTheBandWidth() {
        // Shank angle near zero: mean ≈ 0.25°, SD ≈ 0.96°. A coefficient of variation would be ≈ 3.8.
        let nearZero = [-1.0, 1.0, 0.5, 0.5]
        let deviation = Stats.standardDeviation(nearZero) ?? .nan
        let term = model.components(for: .shankAngleAtIC, evidence: evidence(steps: 4, values: nearZero), conditions: conditions()).consistency
        XCTAssertEqual(term, 1 - deviation / 8, accuracy: 1e-12, "S3 band 0–8° → scale 8")
        XCTAssertGreaterThan(term, 0.85)
        // A spread as wide as the whole band scores 0; it never goes negative.
        XCTAssertEqual(ConfidenceModel.consistency(stepValues: [0, 30, 0, 30], scale: 8), 0)
        // Identical steps score 1; fewer than two steps cannot show consistency.
        XCTAssertEqual(ConfidenceModel.consistency(stepValues: [5, 5, 5], scale: 8), 1)
        XCTAssertEqual(ConfidenceModel.consistency(stepValues: [5], scale: 8), 0)
        XCTAssertEqual(ConfidenceModel.consistency(stepValues: [], scale: 8), 0)
        // Speed-aware scale: the cadence band is 18 spm wide at 3.3 m/s.
        let cadence = model.components(for: .cadence, evidence: evidence(values: [168, 172, 168, 172, 168, 172]), conditions: conditions()).consistency
        XCTAssertEqual(cadence, 1 - (Stats.standardDeviation([168, 172, 168, 172, 168, 172]) ?? 0) / 18, accuracy: 1e-12)
        // S9 has no band: the width of the midfoot interval (−1.6…8°) is the scale.
        XCTAssertEqual(model.variabilityScale(for: .footStrikeAngle, evidence: evidence(), conditions: conditions()) ?? 0, 9.6, accuracy: 1e-12)
        // No scale at all: plain SD ÷ |median|.
        XCTAssertEqual(ConfidenceModel.consistency(stepValues: [90, 110], scale: nil), 1 - (Stats.standardDeviation([90, 110]) ?? 0) / 100, accuracy: 1e-12)
    }

    // MARK: - Table ceilings

    /// S1 "high at ≥ 60 fps and ≥ 6 steps".
    func testCadenceIsHighAtSixtyFramesAndSixSteps() {
        for fps in [FPSTier.fps60, .fps120, .fps240] {
            XCTAssertEqual(model.assess(.cadence, evidence: evidence(steps: 6), conditions: conditions(fps: fps)).tier, .high, "\(fps)")
        }
        let slow = model.assess(.cadence, evidence: evidence(steps: 6), conditions: conditions(fps: .below60))
        XCTAssertEqual(slow.tier, .medium)
        XCTAssertTrue(slow.reasons.contains(.lowFps))
        let few = model.assess(.cadence, evidence: evidence(steps: 5), conditions: conditions())
        XCTAssertEqual(few.uncappedTier, .high, "five of six steps still scores high")
        XCTAssertEqual(few.tier, .medium, "… but fewer than the required steps is never high")
        XCTAssertTrue(few.reasons.contains(.fewSteps))
    }

    /// The best tier each row allows: S2 medium, S3/S4 medium-high, S5 medium, S6 medium, S7 medium, S9 medium.
    func testTableCeilings() {
        let ideal = conditions()
        let expected: [(MetricID, ConfidenceTier)] = [
            (.cadence, .high), (.footLandingDistance, .medium), (.shankAngleAtIC, .high), (.kneeFlexionAtIC, .high),
            (.peakStanceKneeFlexion, .medium), (.trunkLean, .medium), (.verticalOscillation, .medium), (.verticalRatio, .medium),
            (.groundContactTime, .high), (.dutyFactor, .high), (.footStrikeAngle, .medium), (.speed, .high), (.stepLength, .high),
        ]
        for (metric, tier) in expected {
            let assessed = model.assess(metric, evidence: evidence(hip: 0.9, shoulder: 0.9), conditions: ideal)
            XCTAssertEqual(assessed.uncappedTier, .high, metric.rawValue)
            XCTAssertEqual(assessed.tier, tier, metric.rawValue)
            XCTAssertEqual(assessed.reasons, [], "\(metric.rawValue): a table ceiling alone is not a reason")
        }
    }

    // MARK: - Caps and downgrades

    /// S8 "high @240, medium @120"; "at 60 fps … capped low"; below 60 fps not reported.
    func testContactTimeFrameRateCaps() {
        for metric in [MetricID.groundContactTime, .dutyFactor] {
            XCTAssertEqual(model.assess(metric, evidence: evidence(), conditions: conditions(fps: .fps240)).tier, .high)
            let at120 = model.assess(metric, evidence: evidence(), conditions: conditions(fps: .fps120))
            XCTAssertEqual(at120.tier, .medium)
            XCTAssertEqual(at120.reasons, [.lowFps])
            var estimate = evidence()
            estimate.frameRateReason = .contactTimeEstimate
            let at60 = model.assess(metric, evidence: estimate, conditions: conditions(fps: .fps60))
            XCTAssertEqual(at60.tier, .low)
            XCTAssertEqual(at60.reasons, [.contactTimeEstimate])
            let below = model.assess(metric, evidence: evidence(), conditions: conditions(fps: .below60))
            XCTAssertEqual(below.tier, .notReported)
            XCTAssertTrue(below.reasons.contains(.lowFps))
        }
    }

    /// S9 "medium at ≥ 120 fps; else notReported".
    func testFootStrikeFrameRateRule() {
        XCTAssertEqual(model.assess(.footStrikeAngle, evidence: evidence(), conditions: conditions(fps: .fps240)).tier, .medium)
        XCTAssertEqual(model.assess(.footStrikeAngle, evidence: evidence(), conditions: conditions(fps: .fps120)).tier, .medium)
        for fps in [FPSTier.fps60, .below60] {
            let assessed = model.assess(.footStrikeAngle, evidence: evidence(), conditions: conditions(fps: fps))
            XCTAssertEqual(assessed.tier, .notReported, "\(fps)")
            XCTAssertTrue(assessed.reasons.contains(.lowFps))
        }
    }

    /// §4.1 [F]: without FootPose S2 and S8 are capped at low, S9 becomes notReported. Assumption: S3 and S4 are
    /// capped at medium, because ankle-derived events blur "at IC".
    func testFootModelCaps() {
        let noFoot = conditions(foot: false)
        for metric in [MetricID.footLandingDistance, .groundContactTime, .dutyFactor] {
            let assessed = model.assess(metric, evidence: evidence(hip: 0.9), conditions: noFoot)
            XCTAssertEqual(assessed.tier, .low, metric.rawValue)
            XCTAssertEqual(assessed.reasons, [.noFootModel], metric.rawValue)
        }
        let strike = model.assess(.footStrikeAngle, evidence: evidence(), conditions: noFoot)
        XCTAssertEqual(strike.tier, .notReported)
        XCTAssertEqual(strike.reasons, [.noFootModel])
        for metric in [MetricID.shankAngleAtIC, .kneeFlexionAtIC] {
            let assessed = model.assess(metric, evidence: evidence(), conditions: noFoot)
            XCTAssertEqual(assessed.tier, .medium, metric.rawValue)
            XCTAssertEqual(assessed.reasons, [.noFootModel], metric.rawValue)
        }
        // Metrics that never needed the foot model are untouched.
        for metric in [MetricID.cadence, .peakStanceKneeFlexion, .trunkLean, .verticalOscillation, .speed] {
            let assessed = model.assess(metric, evidence: evidence(shoulder: 0.9), conditions: noFoot)
            XCTAssertFalse(assessed.reasons.contains(.noFootModel), metric.rawValue)
        }
    }

    /// View: "Measure only what the view can see."
    func testViewCap() {
        for metric in MetricID.allCases where metric.view == .side {
            let assessed = model.assess(metric, evidence: evidence(), conditions: conditions(view: .rear))
            XCTAssertEqual(assessed.tier, .notReported, metric.rawValue)
            XCTAssertEqual(assessed.reasons, [.viewCannotSeeMetric], metric.rawValue)
        }
        for metric in MetricID.allCases where metric.view == .rear {
            let assessed = model.assess(metric, evidence: evidence(hip: 0.9), conditions: conditions(view: .side))
            XCTAssertEqual(assessed.tier, .notReported, metric.rawValue)
            XCTAssertEqual(assessed.reasons, [.viewCannotSeeMetric], metric.rawValue)
        }
    }

    /// S2 "medium; downgrade on perpendicularity/hip uncertainty".
    func testFootLandingDowngrades() {
        let good = model.assess(.footLandingDistance, evidence: evidence(hip: 0.8), conditions: conditions())
        XCTAssertEqual(good.tier, .medium)
        let skewed = CaptureQuality(perpendicularity: 0.6, frameRate: 1, runnerSize: 1, steadiness: 1)
        let perpendicularity = model.assess(.footLandingDistance, evidence: evidence(hip: 0.8), conditions: conditions(quality: skewed))
        XCTAssertEqual(perpendicularity.tier, .low)
        XCTAssertEqual(perpendicularity.reasons, [.poorPerpendicularity])
        let edge = CaptureQuality(perpendicularity: 0.7, frameRate: 1, runnerSize: 1, steadiness: 1)
        XCTAssertEqual(model.assess(.footLandingDistance, evidence: evidence(hip: 0.8), conditions: conditions(quality: edge)).tier, .medium,
                       "exactly at the threshold is not poor")
        let hip = model.assess(.footLandingDistance, evidence: evidence(hip: 0.55), conditions: conditions())
        XCTAssertEqual(hip.tier, .low)
        XCTAssertEqual(hip.reasons, [.lowHipConfidence])
        XCTAssertEqual(model.assess(.footLandingDistance, evidence: evidence(hip: 0.6), conditions: conditions()).tier, .medium)
        // Both at once: still low. A downgrade lowers trust; it does not hide the value.
        let both = model.assess(.footLandingDistance, evidence: evidence(hip: 0.4), conditions: conditions(quality: skewed))
        XCTAssertEqual(both.tier, .low)
        XCTAssertEqual(Set(both.reasons), [.poorPerpendicularity, .lowHipConfidence])
        // The same camera angle does not downgrade a metric whose row has no such rule.
        XCTAssertEqual(model.assess(.kneeFlexionAtIC, evidence: evidence(), conditions: conditions(quality: skewed)).tier, .high)
    }

    /// S6 "medium; downgrade if shoulder conf < 0.5".
    func testTrunkLeanShoulderDowngrade() {
        XCTAssertEqual(model.assess(.trunkLean, evidence: evidence(shoulder: 0.5), conditions: conditions()).tier, .medium)
        let weak = model.assess(.trunkLean, evidence: evidence(shoulder: 0.49), conditions: conditions())
        XCTAssertEqual(weak.tier, .low)
        XCTAssertEqual(weak.reasons, [.lowShoulderConfidence])
    }

    /// S11 "medium overground, high treadmill".
    func testSpeedEnvironmentCeiling() {
        let entered = MetricEvidence(keypointConfidence: 1, validSteps: 0, consistencyOverride: 1, stepsOverride: 1, usesScale: false)
        XCTAssertEqual(model.assess(.speed, evidence: entered, conditions: conditions(environment: .treadmill)).tier, .high)
        let tracked = MetricEvidence(keypointConfidence: 0.9, validSteps: 0, consistencyOverride: 1, stepsOverride: 1, usesScale: true)
        let outdoor = model.assess(.speed, evidence: tracked, conditions: conditions(environment: .outdoor))
        XCTAssertEqual(outdoor.uncappedTier, .high)
        XCTAssertEqual(outdoor.tier, .medium)
        XCTAssertEqual(model.assess(.stepLength, evidence: evidence(), conditions: conditions(environment: .outdoor)).tier, .medium)
        XCTAssertEqual(model.assess(.stepLength, evidence: evidence(usesScale: false), conditions: conditions(environment: .treadmill)).tier, .high)
    }

    /// Imported clips skipped the live gates: never high.
    func testImportedClipCap() {
        let imported = conditions(imported: true)
        for metric in [MetricID.cadence, .shankAngleAtIC, .kneeFlexionAtIC, .groundContactTime] {
            let assessed = model.assess(metric, evidence: evidence(), conditions: imported)
            XCTAssertEqual(assessed.tier, .medium, metric.rawValue)
            XCTAssertEqual(assessed.reasons, [.importedClip], metric.rawValue)
        }
        // A row that is medium at best is not lowered by it, so it is not given as a reason.
        let knee = model.assess(.peakStanceKneeFlexion, evidence: evidence(), conditions: imported)
        XCTAssertEqual(knee.tier, .medium)
        XCTAssertEqual(knee.reasons, [])
    }

    /// Unknown gravity downgrades the quantities measured against it (S2, S3, S6, S9), not the others.
    func testUnknownGravityDowngrade() {
        let unknown = conditions(gravity: false)
        let expected: [(MetricID, ConfidenceTier)] = [(.footLandingDistance, .low), (.shankAngleAtIC, .medium), (.trunkLean, .low), (.footStrikeAngle, .low)]
        for (metric, tier) in expected {
            let assessed = model.assess(metric, evidence: evidence(hip: 0.9, shoulder: 0.9), conditions: unknown)
            XCTAssertEqual(assessed.tier, tier, metric.rawValue)
            XCTAssertEqual(assessed.reasons, [.gravityUnknown], metric.rawValue)
        }
        for metric in [MetricID.cadence, .kneeFlexionAtIC, .peakStanceKneeFlexion, .groundContactTime, .verticalOscillation] {
            XCTAssertFalse(model.assess(metric, evidence: evidence(), conditions: unknown).reasons.contains(.gravityUnknown), metric.rawValue)
        }
    }

    /// Scale uncertainty downgrades the quantities that need the scale.
    func testScaleUncertaintyDowngrade() {
        let uncertain = conditions(scaleUncertain: true)
        for metric in [MetricID.footLandingDistance, .verticalOscillation, .verticalRatio] {
            let assessed = model.assess(metric, evidence: evidence(hip: 0.9), conditions: uncertain)
            XCTAssertEqual(assessed.tier, .low, metric.rawValue)
            XCTAssertEqual(assessed.reasons, [.scaleUncertain], metric.rawValue)
        }
        let overground = model.assess(.speed, evidence: MetricEvidence(keypointConfidence: 0.9, validSteps: 0, consistencyOverride: 1, stepsOverride: 1),
                                      conditions: conditions(environment: .outdoor, scaleUncertain: true))
        XCTAssertEqual(overground.tier, .low)
        XCTAssertEqual(overground.reasons, [.scaleUncertain])
        // An entered belt speed does not use the scale.
        let belt = model.assess(.speed, evidence: MetricEvidence(keypointConfidence: 1, validSteps: 0, consistencyOverride: 1, stepsOverride: 1, usesScale: false),
                                conditions: conditions(scaleUncertain: true))
        XCTAssertEqual(belt.tier, .high)
        XCTAssertEqual(belt.reasons, [])
        for metric in [MetricID.cadence, .kneeFlexionAtIC, .trunkLean, .groundContactTime] {
            XCTAssertFalse(model.assess(metric, evidence: evidence(shoulder: 0.9), conditions: uncertain).reasons.contains(.scaleUncertain), metric.rawValue)
        }
    }

    func testMissingStandingCalibrationDowngradesFootStrike() {
        let assessed = model.assess(.footStrikeAngle, evidence: evidence(standing: false), conditions: conditions())
        XCTAssertEqual(assessed.tier, .low)
        XCTAssertEqual(assessed.reasons, [.noStandingCalibration])
    }

    /// v1.1 rules that are already data: R1 "requires hip keypoint confidence ≥ 0.6"; S13 "notReported if one direction".
    func testRulesOfTheLaterMetrics() {
        let rear = conditions(view: .rear)
        XCTAssertEqual(model.assess(.pelvicDropLeft, evidence: evidence(hip: 0.6), conditions: rear).tier, .medium)
        let weak = model.assess(.pelvicDropLeft, evidence: evidence(hip: 0.59), conditions: rear)
        XCTAssertEqual(weak.tier, .notReported)
        XCTAssertEqual(weak.reasons, [.lowHipConfidence])
        let single = model.assess(.symmetryFootLanding, evidence: evidence(), conditions: conditions(bothDirections: false))
        XCTAssertEqual(single.tier, .notReported)
        XCTAssertEqual(single.reasons, [.singleDirection])
        XCTAssertEqual(model.assess(.symmetryFootLanding, evidence: evidence(), conditions: conditions(bothDirections: true)).tier, .high)
    }

    // MARK: - Reasons

    /// "Store reasons" for everything that lowered the tier: weak terms of the score are named.
    func testWeakTermsAreNamed() {
        let blurry = model.assess(.kneeFlexionAtIC, evidence: evidence(keypoints: 0.4), conditions: conditions())
        XCTAssertTrue(blurry.reasons.contains(.lowKeypointConfidence))
        let erratic = model.assess(.kneeFlexionAtIC, evidence: evidence(steps: 4, values: [5, 25, 5, 25]), conditions: conditions())
        XCTAssertTrue(erratic.reasons.contains(.highStepVariability))
        let few = model.assess(.kneeFlexionAtIC, evidence: evidence(steps: 2), conditions: conditions())
        XCTAssertTrue(few.reasons.contains(.fewSteps))
        let poor = CaptureQuality(perpendicularity: 0.4, frameRate: 0.3, runnerSize: 0.4, steadiness: 0.4)
        let capture = model.assess(.kneeFlexionAtIC, evidence: evidence(), conditions: conditions(quality: poor))
        XCTAssertEqual(Set(capture.reasons), [.poorPerpendicularity, .lowFps, .runnerTooSmall, .unsteadyCamera])
        // A value withheld by the score alone still says why.
        let hopeless = model.assess(.kneeFlexionAtIC, evidence: MetricEvidence(keypointConfidence: 0.1, validSteps: 0), conditions: conditions())
        XCTAssertEqual(hopeless.tier, .notReported)
        XCTAssertFalse(hopeless.reasons.isEmpty)
        // Reasons a calculator adds for information travel with the assessment without changing the tier.
        var informed = evidence()
        informed.additionalReasons = [.speedUnknown]
        let noted = model.assess(.cadence, evidence: informed, conditions: conditions())
        XCTAssertEqual(noted.tier, .high)
        XCTAssertEqual(noted.reasons, [.speedUnknown])
    }

    func testReasonsNeverRepeat() {
        let quality = CaptureQuality(perpendicularity: 0.3, frameRate: 0.3, runnerSize: 1, steadiness: 1)
        let assessed = model.assess(.footLandingDistance, evidence: evidence(steps: 1, hip: 0.2),
                                    conditions: conditions(fps: .below60, quality: quality, imported: true, gravity: false, foot: false, scaleUncertain: true))
        XCTAssertEqual(Set(assessed.reasons).count, assessed.reasons.count)
        XCTAssertTrue(assessed.reasons.contains(.poorPerpendicularity))
        XCTAssertTrue(assessed.reasons.contains(.noFootModel))
    }

    func testDowngradeNeverGoesBelowLow() {
        XCTAssertEqual(ConfidenceModel.loweredOneTier(.high), .medium)
        XCTAssertEqual(ConfidenceModel.loweredOneTier(.medium), .low)
        XCTAssertEqual(ConfidenceModel.loweredOneTier(.low), .low)
        XCTAssertEqual(ConfidenceModel.loweredOneTier(.notReported), .notReported)
    }

    func testConditionsAreReadOffAClip() throws {
        let scenario = try Scenario(SyntheticRunnerConfig.typical.clip(fps: 120, seconds: 3), catalog: try Fixtures.catalog())
        let read = MeasurementConditions(capture: scenario.run.capture, gait: scenario.gait, track: scenario.run.track, flags: .defaults, speedMetersPerSecond: 3.3)
        XCTAssertEqual(read.view, .side)
        XCTAssertEqual(read.environment, .treadmill)
        XCTAssertEqual(read.fpsTier, .fps120)
        XCTAssertTrue(read.footModelAvailable)
        XCTAssertFalse(read.scaleIsUncertain)
        XCTAssertFalse(read.hasBothDirections)
        // Flag `footPose` off → the fallback applies even though the keypoints are there (spec §4.1).
        let flagged = MeasurementConditions(capture: scenario.run.capture, gait: scenario.gait, track: scenario.run.track,
                                            flags: FeatureFlags(overrides: [.footPose: false]), speedMetersPerSecond: 3.3)
        XCTAssertFalse(flagged.footModelAvailable)
        var fallback = scenario.gait
        fallback.scale?.method = .legLengthFallback
        XCTAssertTrue(MeasurementConditions(capture: scenario.run.capture, gait: fallback, track: scenario.run.track, flags: .defaults,
                                            speedMetersPerSecond: nil).scaleIsUncertain)
        fallback.scale = nil
        XCTAssertTrue(MeasurementConditions(capture: scenario.run.capture, gait: fallback, track: scenario.run.track, flags: .defaults,
                                            speedMetersPerSecond: nil).scaleIsUncertain)
    }
}
