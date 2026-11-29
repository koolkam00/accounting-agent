import Core
import Foundation
import TestSupport
import XCTest
@testable import MetricsKit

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
