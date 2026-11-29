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
