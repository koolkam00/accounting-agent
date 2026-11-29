import Core
import Foundation
import TestSupport
import XCTest
@testable import MetricsKit

final class EstimatorTests: XCTestCase {
    /// S1: N contacts span N − 1 steps; passes are pooled as total steps ÷ total time.
    func testCadenceCountsIntervalsAndPoolsPasses() {
        func contact(_ time: Double, _ side: BodySide, frame: Int) -> GaitEvent {
            GaitEvent(kind: .initialContact, side: side, frameIndex: frame, time: time, keypointConfidence: 0.8)
        }
        // Pass 0: 7 contacts 0.35 s apart; pass 1: 4 contacts 0.36 s apart.
        var steps: [Step] = []
        for index in 0..<7 {
            steps.append(Step(index: steps.count, passIndex: 0, side: index % 2 == 0 ? .left : .right, isNearSide: index % 2 == 0,
                              initialContact: contact(1 + 0.35 * Double(index), index % 2 == 0 ? .left : .right, frame: index)))
        }
        for index in 0..<4 {
            steps.append(Step(index: steps.count, passIndex: 1, side: index % 2 == 0 ? .right : .left, isNearSide: index % 2 == 0,
                              initialContact: contact(20 + 0.36 * Double(index), index % 2 == 0 ? .right : .left, frame: 100 + index)))
        }
        let estimate = CadenceEstimator.estimate(gait: GaitAnalysis(events: [], steps: steps))
        XCTAssertEqual(estimate.stepCount, 9, "6 + 3 intervals: the gap between passes is not a step")
        XCTAssertEqual(try XCTUnwrap(estimate.stepsPerMinute), 9 / (6 * 0.35 + 3 * 0.36) * 60, accuracy: 1e-9)
        XCTAssertEqual(estimate.eventConfidence, 0.8, accuracy: 1e-12)
        // The literal "count ÷ span" would give 7 ÷ 2.1 s = 200 spm for the first pass instead of 171.
        let firstPass = CadenceEstimator.estimate(gait: GaitAnalysis(events: [], steps: Array(steps.prefix(7))))
        XCTAssertEqual(try XCTUnwrap(firstPass.stepsPerMinute), 60 / 0.35, accuracy: 1e-9)
        // A step rejected for implausible timing is not a contact; other rejections still are.
        var withFalseContact = Array(steps.prefix(7))
        withFalseContact.append(Step(index: 99, passIndex: 0, side: .left, isNearSide: true, initialContact: contact(1.1, .left, frame: 50),
                                     rejection: .implausibleTiming))
        XCTAssertEqual(CadenceEstimator.estimate(gait: GaitAnalysis(events: [], steps: withFalseContact)).stepCount, 6)
        withFalseContact[2].rejection = .lowKeypointConfidence
        XCTAssertEqual(CadenceEstimator.estimate(gait: GaitAnalysis(events: [], steps: withFalseContact)).stepCount, 6)
        // Nothing to count.
        XCTAssertNil(CadenceEstimator.estimate(gait: GaitAnalysis(events: [], steps: [])).stepsPerMinute)
        XCTAssertNil(CadenceEstimator.estimate(gait: GaitAnalysis(events: [], steps: [steps[0]])).stepsPerMinute)
        // Without steps the raw contact events are used.
        let events = (0..<5).map { contact(0.4 * Double($0), .left, frame: $0) }
        XCTAssertEqual(try XCTUnwrap(CadenceEstimator.estimate(gait: GaitAnalysis(events: events, steps: [])).stepsPerMinute), 150, accuracy: 1e-9)
    }

    func testSummaryStatistics() {
        XCTAssertEqual(SummaryStatistic.median.value(of: [3, 1, 2]), 2)
        XCTAssertEqual(SummaryStatistic.mean.value(of: [1, 2, 6]), 3)
        XCTAssertEqual(try XCTUnwrap(SummaryStatistic.harmonicMean.value(of: [120, 240])), 160, accuracy: 1e-9)
        XCTAssertNil(SummaryStatistic.harmonicMean.value(of: [120, 0]))
        XCTAssertNil(SummaryStatistic.median.value(of: []))
    }

    func testPassGeometryFollowsGravityAndDirection() throws {
        let pass = RunPass(index: 0, firstFrameIndex: 0, lastFrameIndex: 9, direction: .rightToLeft, nearSide: .left)
        let level = try XCTUnwrap(PassGeometry(pass: pass, gravityDown: Vector2(x: 0, y: 2)))
        XCTAssertEqual(level.forward, Vector2(x: -1, y: 0))
        XCTAssertEqual(level.down, Vector2(x: 0, y: 1))
        XCTAssertEqual(level.height(Vector2(x: 5, y: 100)), -100)
        XCTAssertEqual(level.along(Vector2(x: 5, y: 100)), -5)
        XCTAssertEqual(level.frames(in: 4), 0...3)
        XCTAssertNil(level.frames(in: 0))
        XCTAssertNil(PassGeometry(pass: pass, gravityDown: .zero))
        // Tilted phone: forward stays perpendicular to gravity.
        let tilted = try XCTUnwrap(PassGeometry(pass: pass, gravityDown: Vector2(x: -0.1, y: 0.995)))
        XCTAssertEqual(tilted.forward.dot(tilted.down), 0, accuracy: 1e-12)
        XCTAssertLessThan(tilted.forward.x, 0)
    }

    func testSpeedPassConsistency() {
        XCTAssertEqual(SpeedCalculator.passConsistency([]), 1)
        XCTAssertEqual(SpeedCalculator.passConsistency([3.3]), 1)
        XCTAssertEqual(SpeedCalculator.passConsistency([3.3, 3.3]), 1)
        XCTAssertEqual(SpeedCalculator.passConsistency([3.0, 3.6]), 0, "passes 18 % apart are not one speed")
        XCTAssertGreaterThan(SpeedCalculator.passConsistency([3.25, 3.35]), 0.7)
    }

    func testBootstrapSeedHashIsStable() {
        XCTAssertEqual(MetricsEngine.stableHash(""), 0xCBF2_9CE4_8422_2325)
        XCTAssertEqual(MetricsEngine.stableHash("a"), 0xAF63_DC4C_8601_EC8C, "FNV-1a reference value")
        XCTAssertNotEqual(MetricsEngine.stableHash("S7"), MetricsEngine.stableHash("S7.ratio"))
    }
}
