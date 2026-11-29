import Core
import Foundation
import TestSupport
import XCTest
@testable import MetricsKit

final class ComparabilityEvaluatorTests: XCTestCase {
    private let evaluator = ComparabilityEvaluator()

    private func session(seed: Int = 1, view: CameraView = .side, environment: CaptureEnvironment = .treadmill, fps: Double = 240,
                         imported: Bool = false, perpendicularity: Double = 1, nearSide: BodySide = .right, speed: Double? = 3.3,
                         version: AnalysisVersion = Samples.analysisVersion(), metrics: [MetricValue]? = nil) -> SessionAnalysis {
        let capture = Samples.captureMetadata(id: Samples.uuid(100 + seed), view: view, environment: environment, fps: fps, isImported: imported,
                                              quality: Samples.captureQuality(perpendicularity: perpendicularity, fps: fps), nearSide: nearSide)
        // A session whose speed is unknown reports no S11 value either.
        let reported = metrics ?? Samples.typicalMetrics().filter { speed != nil || $0.metric != .speed }
        return Samples.sessionAnalysis(id: Samples.uuid(seed), capture: capture, version: version,
                                       gait: Samples.gaitAnalysis(fps: fps, speedMetersPerSecond: speed, nearSide: nearSide),
                                       metrics: reported, speedMetersPerSecond: speed)
    }

    func testIdenticalConditionsAreComparableWithoutCaveats() {
        let assessment = evaluator.assess(session(seed: 1), session(seed: 2))
        XCTAssertTrue(assessment.isComparable)
        XCTAssertEqual(assessment.blockers, [])
        XCTAssertEqual(assessment.cautions, [])
    }

    /// Blockers: different view, different environment, speeds more than 10 % apart.
    func testBlockers() {
        XCTAssertEqual(evaluator.assess(session(), session(view: .rear)).blockers, [.differentView])
        XCTAssertEqual(evaluator.assess(session(), session(environment: .outdoor)).blockers, [.differentEnvironment])
        XCTAssertEqual(evaluator.assess(session(speed: 3.0), session(speed: 3.4)).blockers, [.speedDiffers])
        let all = evaluator.assess(session(speed: 3.0), session(view: .rear, environment: .outdoor, speed: 4.0))
        XCTAssertEqual(all.blockers, [.differentView, .differentEnvironment, .speedDiffers])
        XCTAssertFalse(all.isComparable)
    }

    /// "speeds more than 10 % apart": the difference is taken relative to the mean of the two speeds.
    func testSpeedToleranceBoundary() {
        // 3.135 vs 3.465: mean 3.3, difference 0.33 = exactly 10 % → still comparable.
        XCTAssertTrue(evaluator.assess(session(speed: 3.135), session(speed: 3.465)).isComparable)
        XCTAssertFalse(evaluator.assess(session(speed: 3.13), session(speed: 3.47)).isComparable)
        XCTAssertTrue(evaluator.assess(session(speed: 3.3), session(speed: 3.6)).isComparable, "8.7 % apart")
        // Symmetric.
        XCTAssertEqual(evaluator.assess(session(speed: 3.0), session(speed: 3.4)), evaluator.assess(session(speed: 3.4), session(speed: 3.0)))
        let strict = ComparabilityEvaluator(configuration: .init(speedTolerance: 0.02))
        XCTAssertFalse(strict.assess(session(speed: 3.3), session(speed: 3.4)).isComparable)
    }

    /// Cautions: frame-rate tier, near side, imported clip, perpendicularity, analysis version, unknown speed.
    func testCautionsDoNotBlock() {
        let cases: [(SessionAnalysis, ComparabilityIssue)] = [
            (session(fps: 120), .frameRateTierDiffers),
            (session(nearSide: .left), .differentNearSide),
            (session(imported: true), .importedClip),
            (session(perpendicularity: 0.7), .perpendicularityDiffers),
            (session(version: Samples.analysisVersion(metrics: 2)), .analysisVersionDiffers),
            (session(speed: nil), .speedUnknown),
        ]
        for (other, issue) in cases {
            let assessment = evaluator.assess(session(), other)
            XCTAssertTrue(assessment.isComparable, "\(issue) must not block")
            XCTAssertEqual(assessment.cautions, [issue])
            XCTAssertEqual(assessment.blockers, [])
        }
        // A small difference in camera angle is not worth a caveat.
        XCTAssertEqual(evaluator.assess(session(), session(perpendicularity: 0.9)).cautions, [])
        // Unknown speed is a caution, never the speed blocker.
        XCTAssertEqual(evaluator.assess(session(speed: nil), session(speed: 5)).blockers, [])
    }

    func testIssuesAreListedInAFixedOrder() {
        let assessment = evaluator.assess(session(), session(fps: 60, imported: true, perpendicularity: 0.5, nearSide: .left, speed: nil,
                                                             version: Samples.analysisVersion(bands: 9)))
        XCTAssertEqual(assessment.cautions, [.differentNearSide, .frameRateTierDiffers, .importedClip, .perpendicularityDiffers,
                                             .analysisVersionDiffers, .speedUnknown])
    }

    func testSnapshotOfAClipThatIsNotAnalysedYet() {
        let capture = Samples.captureMetadata(environment: .outdoor, fps: 120, nearSide: .left)
        let snapshot = ComparabilityEvaluator.Snapshot(capture: capture, speedMetersPerSecond: 3.3)
        XCTAssertEqual(snapshot.nearSides, [.left])
        XCTAssertNil(snapshot.version)
        // No version yet → never an "analysis version differs" caution.
        let other = ComparabilityEvaluator.Snapshot(session: session(environment: .outdoor, fps: 120, nearSide: .left))
        XCTAssertEqual(evaluator.assess(snapshot, other), ComparabilityAssessment())
        // Speed falls back to the reported S11 value when the gait analysis carries none.
        var withMetric = session(speed: nil, metrics: [Samples.metricValue(.speed, value: 3.9)])
        withMetric.gait.speedMetersPerSecond = nil
        XCTAssertEqual(ComparabilityEvaluator.Snapshot(session: withMetric).speedMetersPerSecond, 3.9)
    }
}

/// Spec §4.7 "Verdict".
final class ComparisonEngineTests: XCTestCase {
    private var engine: ComparisonEngine!

    override func setUpWithError() throws {
        engine = ComparisonEngine(bands: try Fixtures.catalog())
    }

    private func session(seed: Int, environment: CaptureEnvironment = .treadmill, fps: Double = 240, speed: Double? = 3.3,
                         metrics: [MetricValue]) -> SessionAnalysis {
        let capture = Samples.captureMetadata(id: Samples.uuid(200 + seed), environment: environment, fps: fps)
        return Samples.sessionAnalysis(id: Samples.uuid(seed), capture: capture, metrics: metrics, speedMetersPerSecond: speed)
    }

    /// The whole truth table of the verdict rule.
    func testVerdictTruthTable() {
        let tiers: [ConfidenceTier?] = [nil, .notReported, .low, .medium, .high]
        for before in tiers {
            for after in tiers {
                for comparable in [true, false] {
                    for (delta, mdc) in [(5.0, 3.0), (-5.0, 3.0), (3.0, 3.0), (2.0, 3.0), (0.0, 3.0)] {
                        let verdict = ComparisonEngine.verdict(delta: delta, beforeTier: before, afterTier: after, isComparable: comparable,
                                                               minimumDetectableChange: mdc)
                        let confident = (before ?? .notReported) >= .medium && (after ?? .notReported) >= .medium
                        let expected: ComparisonVerdict?
                        if !confident {
                            expected = nil                      // "Low-confidence metrics in either session → no verdict."
                        } else if !comparable {
                            expected = .notComparable           // "Otherwise notComparable."
                        } else if abs(delta) > mdc {
                            expected = .realChange              // "Comparable, |Δ| > MDC → realChange."
                        } else {
                            expected = .withinNoise             // "Comparable, |Δ| ≤ MDC → withinNoise."
                        }
                        XCTAssertEqual(verdict, expected, "before \(String(describing: before)) after \(String(describing: after)) comparable \(comparable) Δ \(delta)")
                    }
                }
            }
        }
        // A change exactly equal to the MDC is within noise; just above it is real.
        XCTAssertEqual(ComparisonEngine.verdict(delta: 3, beforeTier: .high, afterTier: .high, isComparable: true, minimumDetectableChange: 3), .withinNoise)
        XCTAssertEqual(ComparisonEngine.verdict(delta: -3.0001, beforeTier: .high, afterTier: .medium, isComparable: true, minimumDetectableChange: 3), .realChange)
        // No delta, or no MDC prior → no verdict.
        XCTAssertNil(ComparisonEngine.verdict(delta: nil, beforeTier: .high, afterTier: .high, isComparable: true, minimumDetectableChange: 3))
        XCTAssertNil(ComparisonEngine.verdict(delta: 9, beforeTier: .high, afterTier: .high, isComparable: true, minimumDetectableChange: nil))
        XCTAssertEqual(ComparisonEngine.verdict(delta: 9, beforeTier: .high, afterTier: .high, isComparable: false, minimumDetectableChange: nil), .notComparable)
    }

    func testCompareTwoComparableSessions() throws {
        let before = session(seed: 1, metrics: [
            Samples.metricValue(.cadence, value: 168), Samples.metricValue(.kneeFlexionAtIC, value: 14),
            Samples.metricValue(.trunkLean, value: 7, tier: .low), Samples.metricValue(.groundContactTime, value: 250),
            Samples.metricValue(.speed, value: 3.3), Samples.metricValue(.footStrikeAngle, tier: .notReported),
        ])
        let after = session(seed: 2, metrics: [
            Samples.metricValue(.cadence, value: 172), Samples.metricValue(.kneeFlexionAtIC, value: 16),
            Samples.metricValue(.trunkLean, value: 12), Samples.metricValue(.groundContactTime, value: 241),
            Samples.metricValue(.speed, value: 3.3), Samples.metricValue(.footStrikeAngle, value: 12),
        ])
        let comparison = engine.compare(before: before, after: after)
        XCTAssertEqual(comparison.beforeSessionID, before.id)
        XCTAssertEqual(comparison.afterSessionID, after.id)
        XCTAssertTrue(comparison.comparability.isComparable)
        XCTAssertEqual(comparison.metrics.map(\.metric), [.cadence, .kneeFlexionAtIC, .trunkLean, .groundContactTime, .footStrikeAngle, .speed],
                       "catalog order, only metrics present in either session")
        func row(_ metric: MetricID) throws -> MetricComparison { try XCTUnwrap(comparison.metrics.first { $0.metric == metric }) }

        // Cadence +4 spm against an MDC of 3 → real change.
        XCTAssertEqual(try row(.cadence).delta, 4)
        XCTAssertEqual(try row(.cadence).minimumDetectableChange, 3)
        XCTAssertEqual(try row(.cadence).verdict, .realChange)
        // Knee +2° against an MDC of 3° → within noise.
        XCTAssertEqual(try row(.kneeFlexionAtIC).verdict, .withinNoise)
        // Trunk lean was low-confidence before → no verdict, although the values are shown.
        XCTAssertEqual(try row(.trunkLean).delta, 5)
        XCTAssertNil(try row(.trunkLean).verdict)
        // Contact time −9 ms at 240 fps (MDC 8 ms) → real change.
        XCTAssertEqual(try row(.groundContactTime).minimumDetectableChange, 8)
        XCTAssertEqual(try row(.groundContactTime).verdict, .realChange)
        // Speed has no MDC prior → no verdict.
        XCTAssertNil(try row(.speed).minimumDetectableChange)
        XCTAssertNil(try row(.speed).verdict)
        // Not reported in one session → no number, no delta, no verdict.
        XCTAssertNil(try row(.footStrikeAngle).before)
        XCTAssertEqual(try row(.footStrikeAngle).after, 12)
        XCTAssertNil(try row(.footStrikeAngle).delta)
        XCTAssertNil(try row(.footStrikeAngle).verdict)
    }

    /// S8's MDC depends on frame rate; with mixed frame rates the lower tier (larger MDC) decides.
    func testContactTimeUsesTheMinimumDetectableChangeOfTheLowerFrameRate() {
        let before = session(seed: 1, fps: 240, metrics: [Samples.metricValue(.groundContactTime, value: 250)])
        let after = session(seed: 2, fps: 120, metrics: [Samples.metricValue(.groundContactTime, value: 240, tier: .medium)])
        let comparison = engine.compare(before: before, after: after)
        XCTAssertEqual(comparison.comparability.cautions, [.frameRateTierDiffers])
        XCTAssertEqual(comparison.metrics.first?.minimumDetectableChange, 12)
        XCTAssertEqual(comparison.metrics.first?.verdict, .withinNoise, "−10 ms is inside 12 ms; it would be real at 240 fps (8 ms)")
    }

    func testSessionsThatAreNotComparable() {
        let before = session(seed: 1, metrics: [Samples.metricValue(.cadence, value: 168), Samples.metricValue(.trunkLean, value: 7, tier: .low)])
        let outdoor = session(seed: 2, environment: .outdoor, metrics: [Samples.metricValue(.cadence, value: 180), Samples.metricValue(.trunkLean, value: 7)])
        let comparison = engine.compare(before: before, after: outdoor)
        XCTAssertEqual(comparison.comparability.blockers, [.differentEnvironment])
        XCTAssertEqual(comparison.metrics.first { $0.metric == .cadence }?.verdict, .notComparable)
        XCTAssertEqual(comparison.metrics.first { $0.metric == .cadence }?.delta, 12, "the numbers are still shown")
        XCTAssertNil(comparison.metrics.first { $0.metric == .trunkLean }?.verdict, "low confidence wins: no verdict at all")
        // Speeds more than 10 % apart.
        let faster = session(seed: 3, speed: 4.0, metrics: [Samples.metricValue(.cadence, value: 180)])
        XCTAssertEqual(engine.compare(before: before, after: faster).metrics.first?.verdict, .notComparable)
    }
}
