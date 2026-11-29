import Core
import XCTest
@testable import GaitKit

final class SignalTests: XCTestCase {
    private func frame(_ index: Int, _ time: TimeInterval, x: Double = 0) -> PoseFrame {
        PoseFrame(index: index, timestamp: time, joints: [.leftAnkle: Keypoint(x: x, y: 0, confidence: 0.9)])
    }

    // MARK: GravityAxes

    func testAxesFollowGravityNotTheImage() {
        let level = GravityAxes(gravityDown: .imageDown)
        XCTAssertEqual(level.down, Vector2(x: 0, y: 1))
        XCTAssertEqual(level.right, Vector2(x: 1, y: 0))

        // Camera rolled by 10°: gravity is (−sin, cos); "right" stays perpendicular to it and points to +x.
        let roll = 10 * Double.pi / 180
        let rolled = GravityAxes(gravityDown: Vector2(x: -sin(roll), y: cos(roll)))
        XCTAssertEqual(rolled.right.x, cos(roll), accuracy: 1e-12)
        XCTAssertEqual(rolled.right.y, sin(roll), accuracy: 1e-12)
        XCTAssertEqual(rolled.right.dot(rolled.down), 0, accuracy: 1e-12)
        // A point straight below another (along gravity) has the same horizontal coordinate and is lower.
        let top = Vector2(x: 100, y: 100)
        let bottom = top + rolled.down * 50
        XCTAssertEqual(rolled.across(top), rolled.across(bottom), accuracy: 1e-9)
        XCTAssertEqual(rolled.lowness(bottom) - rolled.lowness(top), 50, accuracy: 1e-9)
    }

    func testUnusableGravityFallsBackToTheImageAxes() {
        for gravity in [Vector2.zero, Vector2(x: .nan, y: 1), Vector2(x: 1, y: 0)] {
            let axes = GravityAxes(gravityDown: gravity)
            XCTAssertEqual(axes.down, .imageDown)
            XCTAssertEqual(axes.right, Vector2(x: 1, y: 0))
        }
        // Not normalised: only the direction matters.
        XCTAssertEqual(GravityAxes(gravityDown: Vector2(x: 0, y: 9.81)).down, Vector2(x: 0, y: 1))
    }

    // MARK: Timeline and resampling

    func testTimelineUsesTheMedianFrameIntervalSoDroppedFramesDoNotStretchIt() throws {
        // 120 fps with frames 3 and 4 dropped.
        let frames = [0, 1, 2, 5, 6, 7, 8].map { frame($0, Double($0) / 120) }
        let timeline = try XCTUnwrap(PassTimeline(frames: frames[...], nominalFPS: 120))
        XCTAssertEqual(timeline.dt, 1 / 120.0, accuracy: 1e-12)
        XCTAssertEqual(timeline.count, 9)
        XCTAssertEqual(timeline.time(8), 8 / 120.0, accuracy: 1e-12)
        XCTAssertEqual(timeline.fps, 120, accuracy: 1e-9)
    }

    func testTimelineNeedsTwoDistinctTimes() {
        XCTAssertNil(PassTimeline(frames: [frame(0, 1)][...], nominalFPS: 60))
        XCTAssertNil(PassTimeline(frames: [frame(0, 1), frame(1, 1)][...], nominalFPS: 60))
        XCTAssertNil(PassTimeline(frames: [PoseFrame]()[...], nominalFPS: 60))
    }

    func testResamplingBridgesShortGapsLinearlyAndLeavesLongGapsInvalid() throws {
        let dt = 1 / 60.0
        let times: [Double] = [0, 1, 2, 4, 5, 9, 10].map { $0 * dt }
        let frames = times.enumerated().map { frame($0.offset, $0.element) }
        let timeline = try XCTUnwrap(PassTimeline(frames: frames[...], nominalFPS: 60))
        XCTAssertEqual(timeline.count, 11)
        let points = times.map { TimedPoint(time: $0, position: Vector2(x: $0 * 600, y: 7)) }       // x = 600·t
        let resampled = ResampledPoints.resample(points, onto: timeline, maximumGap: 0.055)
        // Sample 3 (one missing frame, gap 33 ms) is interpolated; samples 6–8 (gap 67 ms) are not.
        XCTAssertEqual(resampled.isValid, [true, true, true, true, true, true, false, false, false, true, true])
        XCTAssertEqual(resampled.positions[3].x, 3 * dt * 600, accuracy: 1e-9)
        XCTAssertEqual(resampled.positions[3].y, 7, accuracy: 1e-12)
        XCTAssertEqual(resampled.isValid.trueRuns, [0..<6, 9..<11])
    }

    func testResamplingWithNoMeasurementsIsAllInvalid() throws {
        let frames = [frame(0, 0), frame(1, 0.1)]
        let timeline = try XCTUnwrap(PassTimeline(frames: frames[...], nominalFPS: 10))
        let resampled = ResampledPoints.resample([], onto: timeline, maximumGap: 1)
        XCTAssertEqual(resampled.isValid, [false, false])
        XCTAssertEqual([Bool]().trueRuns, [])
        XCTAssertEqual([true, true].trueRuns, [0..<2])
    }

    func testSamplerSkipsRejectedFramesAndLowConfidenceKeypoints() {
        var frames = (0..<5).map { frame($0, Double($0) / 60, x: Double($0)) }
        frames[1].joints[.leftAnkle]?.confidence = 0.01
        frames[3].joints[.leftAnkle] = nil
        let sampler = JointSampler(frames: frames, span: 0...4, rejected: [2], minimumConfidence: 0.05)
        XCTAssertEqual(sampler.points(.leftAnkle).map(\.position.x), [0, 4])
        XCTAssertTrue(sampler.points(.rightAnkle).isEmpty)
    }

    func testNearestFrameIsTheClosestInTimeWithinThePass() {
        let frames = [0.0, 0.1, 0.2, 0.5, 0.6].enumerated().map { frame($0.offset, $0.element) }
        XCTAssertEqual(PassEventDetector.nearestFrame(to: 0.04, frames: frames, span: 0...4), 0)
        XCTAssertEqual(PassEventDetector.nearestFrame(to: 0.06, frames: frames, span: 0...4), 1)
        XCTAssertEqual(PassEventDetector.nearestFrame(to: 0.34, frames: frames, span: 0...4), 2)
        XCTAssertEqual(PassEventDetector.nearestFrame(to: 0.36, frames: frames, span: 0...4), 3)
        XCTAssertEqual(PassEventDetector.nearestFrame(to: 9, frames: frames, span: 0...4), 4)
        XCTAssertEqual(PassEventDetector.nearestFrame(to: -1, frames: frames, span: 1...3), 1, "never outside the pass")
        XCTAssertEqual(PassEventDetector.nearestFrame(to: 9, frames: frames, span: 1...3), 3)
    }
}
