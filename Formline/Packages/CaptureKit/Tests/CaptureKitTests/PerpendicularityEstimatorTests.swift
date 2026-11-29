import Core
import TestSupport
import XCTest
@testable import CaptureKit

/// Camera yaw read off the runner's shoulders and hips, against the synthetic camera's known yaw.
final class PerpendicularityEstimatorTests: XCTestCase {
    private let estimator = PerpendicularityEstimator()

    private func makeRun(yaw: Double, _ change: (inout SyntheticRunnerConfig) -> Void = { _ in }) throws -> SyntheticRun {
        var config = SyntheticRunnerConfig.yawed(degrees: yaw)
        config.durationSeconds = 2
        change(&config)
        return try SyntheticRunner(config: config).generate()
    }

    func testNamedConstants() {
        XCTAssertEqual(PerpendicularityEstimator.yawForZeroScoreDegrees, 30)
        XCTAssertEqual(CaptureAnthropometry.shoulderWidthShareOfHeight, 0.259)
        XCTAssertEqual(CaptureAnthropometry.hipWidthShareOfHeight, 0.191)
        XCTAssertEqual(CaptureAnthropometry.torsoShareOfHeight, 0.288)
        XCTAssertEqual(CaptureAnthropometry.ankleToNoseShareOfHeight, 0.94)
    }

    /// Task rule: "perpendicularity vs synthetic yaw". On the noise-free standing pose the yaw is recovered to
    /// 1e-6°, whichever way the camera is turned, and the score equals the synthetic capture quality term.
    func testStandingPoseRecoversTheSyntheticYaw() throws {
        for yaw in [0.0, 3, 8, 12, 20, 29, -12] {
            let run = try makeRun(yaw: yaw)
            let estimate = try XCTUnwrap(estimator.estimate(frames: run.standingFrames, gravityDown: run.capture.gravityDown), "yaw \(yaw)")
            XCTAssertEqual(estimate.yawDegrees, abs(yaw), accuracy: 1e-6, "yaw \(yaw)")
            XCTAssertEqual(estimate.score, run.capture.quality.perpendicularity, accuracy: 1e-8, "yaw \(yaw)")
            XCTAssertEqual(estimate.frameCount, run.standingFrames.count)
        }
    }

    /// While running, the trunk leans (about 7°), which shortens the measured torso along the direction of
    /// travel by cos(yaw) and so nudges the estimate. Tolerance: 0.5° on the noise-free clip.
    func testRunningFramesRecoverTheYawToHalfADegree() throws {
        for yaw in [0.0, 10, 20] {
            let run = try makeRun(yaw: yaw)
            let estimate = try XCTUnwrap(estimator.estimate(frames: run.cleanTrack.frames, gravityDown: run.capture.gravityDown))
            XCTAssertEqual(estimate.yawDegrees, yaw, accuracy: 0.5, "yaw \(yaw)")
        }
    }

    /// Unsigned separations pick up keypoint noise as apparent yaw. With 2.5 px of noise on a runner 594 px tall
    /// the median over a clip reads about 2° at a true 0° and is within 2.5° at 15°. Tolerances as stated.
    func testNoisyFramesAreBiasedUpwardsByNoMoreThanAFewDegrees() throws {
        let square = try makeRun(yaw: 0) { $0.keypointNoisePixels = 2.5; $0.farSideNoiseMultiplier = 1.5 }
        let atZero = try XCTUnwrap(estimator.estimate(frames: square.track.frames, gravityDown: .imageDown))
        XCTAssertLessThan(atZero.yawDegrees, 3.0)
        XCTAssertGreaterThan(atZero.score, 0.9)
        let turned = try makeRun(yaw: 15) { $0.keypointNoisePixels = 2.5; $0.farSideNoiseMultiplier = 1.5 }
        let atFifteen = try XCTUnwrap(estimator.estimate(frames: turned.track.frames, gravityDown: .imageDown))
        XCTAssertEqual(atFifteen.yawDegrees, 15, accuracy: 2.5)
        // The median standing pose (what the capture actually uses) removes most of that bias: within 1°.
        let pose = StandingCalibrator.medianPose(of: square.standingFrames, minimumConfidence: 0.3)
        XCTAssertLessThan(try XCTUnwrap(estimator.estimate(pose: pose, gravityDown: .imageDown)).yawDegrees, 1.0)
    }

    /// A rolled camera is not a yawed camera: "horizontal" is perpendicular to gravity, so the yaw is still exact.
    /// (The effect is small. Treating the image x-axis as horizontal would only shrink the separation by
    /// cos(roll): asin(sin 10° · cos 8°) = 9.90°.)
    func testRollDoesNotReadAsYaw() throws {
        let run = try makeRun(yaw: 10) { $0.cameraRollDegrees = 8 }
        let withGravity = try XCTUnwrap(estimator.estimate(frames: run.standingFrames, gravityDown: run.capture.gravityDown))
        XCTAssertEqual(withGravity.yawDegrees, 10, accuracy: 1e-6)
        let ignoringGravity = try XCTUnwrap(estimator.estimate(frames: run.standingFrames, gravityDown: .imageDown))
        let expected = asin(sin(10 * Double.pi / 180) * cos(8 * Double.pi / 180)) * 180 / Double.pi
        XCTAssertEqual(ignoringGravity.yawDegrees, expected, accuracy: 1e-6)
    }

    func testScoreFallsLinearlyToZeroAtThirtyDegrees() {
        XCTAssertEqual(PerpendicularityEstimator.score(forYawDegrees: 0), 1)
        XCTAssertEqual(PerpendicularityEstimator.score(forYawDegrees: 15), 0.5, accuracy: 1e-12)
        XCTAssertEqual(PerpendicularityEstimator.score(forYawDegrees: -15), 0.5, accuracy: 1e-12)
        XCTAssertEqual(PerpendicularityEstimator.score(forYawDegrees: 30), 0)
        XCTAssertEqual(PerpendicularityEstimator.score(forYawDegrees: 75), 0)
        XCTAssertEqual(PerpendicularityEstimator.score(forYawDegrees: .nan), 0)
    }

    func testEitherPairAloneIsEnoughAndFacingTheCameraSaturatesAtNinety() throws {
        let pose = TestFigure.standing(bodyHeight: 600, yawDegrees: 14)
        XCTAssertEqual(try XCTUnwrap(estimator.estimate(pose: pose, gravityDown: .imageDown)).yawDegrees, 14, accuracy: 1e-9)
        // With one of a pair hidden, the torso is measured to the joint that is seen: within 0.2° here.
        var hipsOnly = pose
        hipsOnly.joints[.leftShoulder]?.confidence = 0.1
        XCTAssertEqual(try XCTUnwrap(estimator.estimate(pose: hipsOnly, gravityDown: .imageDown)).yawDegrees, 14, accuracy: 0.2)
        var shouldersOnly = pose
        shouldersOnly.joints[.rightHip] = nil
        XCTAssertEqual(try XCTUnwrap(estimator.estimate(pose: shouldersOnly, gravityDown: .imageDown)).yawDegrees, 14, accuracy: 0.2)
        var neither = hipsOnly
        neither.joints[.rightHip] = nil
        XCTAssertNil(estimator.estimate(pose: neither, gravityDown: .imageDown))
        // Facing the camera: full shoulder width on show.
        let facing = TestFigure.standing(bodyHeight: 600, yawDegrees: 90)
        let estimate = try XCTUnwrap(estimator.estimate(pose: facing, gravityDown: .imageDown))
        XCTAssertEqual(estimate.yawDegrees, 90, accuracy: 1e-6)
        XCTAssertEqual(estimate.score, 0)
    }

    func testNothingIsClaimedForTheRearViewOrWithoutData() {
        let pose = TestFigure.standing(bodyHeight: 600)
        XCTAssertNil(estimator.estimate(pose: pose, gravityDown: .imageDown, view: .rear), "rear view is v1.1")
        XCTAssertNil(estimator.estimate(frames: [], gravityDown: .imageDown))
        XCTAssertNil(estimator.estimate(pose: pose, gravityDown: .zero))
        XCTAssertNil(estimator.estimate(pose: PoseFrame(index: 0, timestamp: 0, joints: [:]), gravityDown: .imageDown))
    }
}
