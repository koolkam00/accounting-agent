import Core
import Foundation
import TestSupport
import XCTest
@testable import MetricsKit

/// Spec §4.7: "Then apply the caps from the tables (fps, FootPose availability, view)", plus the downgrades.
final class ConfidenceCapsTests: ConfidenceTestCase {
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
}
