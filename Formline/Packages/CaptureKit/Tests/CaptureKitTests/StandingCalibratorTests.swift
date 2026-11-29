import Core
import TestSupport
import XCTest
@testable import CaptureKit

/// `StandingCalibrator` against the synthetic runner's standing recording and its exact calibration.
final class StandingCalibratorTests: XCTestCase {
    private func makeRun(_ change: (inout SyntheticRunnerConfig) -> Void = { _ in }) throws -> SyntheticRun {
        var config = SyntheticRunnerConfig.typical
        config.durationSeconds = 1
        change(&config)
        return try SyntheticRunner(config: config).generate()
    }

    private func calibrate(_ frames: [PoseFrame], gravityDown: Vector2 = .imageDown,
                           configuration: StandingCalibrator.Configuration = .init()) -> (StandingCalibration?, [StandingCalibrator.Progress]) {
        var calibrator = StandingCalibrator(configuration: configuration)
        var progress: [StandingCalibrator.Progress] = []
        for frame in frames {
            let step = calibrator.add(frame, gravityDown: gravityDown)
            progress.append(step)
            if case .complete(let calibration) = step { return (calibration, progress) }
        }
        return (nil, progress)
    }

    func testDefaults() {
        let configuration = StandingCalibrator.Configuration()
        XCTAssertEqual(configuration.stableDurationSeconds, 1.0, "pose stable for ~1 s")
        XCTAssertEqual(configuration.stillnessShareOfBodyHeight, 0.02)
        XCTAssertEqual(configuration.minimumFrameCount, 5)
        XCTAssertEqual(configuration.minimumJointConfidence, 0.3)
    }

    /// Task rule: "calibrator on SyntheticRun.standingFrames (matches the synthetic calibration)".
    /// Noise-free frames: every field matches to 1e-9 px / degrees, at every frame rate.
    func testMatchesTheSyntheticCalibrationExactlyOnNoiseFreeFrames() throws {
        for fps in [60.0, 120, 240] {
            let run = try makeRun { $0.fps = fps }
            let (calibration, progress) = calibrate(run.standingFrames, gravityDown: run.capture.gravityDown)
            let measured = try XCTUnwrap(calibration, "\(fps) fps: one second of standing must complete the calibration")
            let expected = run.standingCalibration
            XCTAssertEqual(progress.count, run.standingFrames.count, "it takes the whole second, no less")
            XCTAssertEqual(measured.ankleToNosePixels, expected.ankleToNosePixels, accuracy: 1e-9)
            XCTAssertEqual(try XCTUnwrap(measured.legLengthPixels), try XCTUnwrap(expected.legLengthPixels), accuracy: 1e-9)
            XCTAssertEqual(try XCTUnwrap(measured.standingFootAngleLeftDegrees), try XCTUnwrap(expected.standingFootAngleLeftDegrees), accuracy: 1e-9)
            XCTAssertEqual(try XCTUnwrap(measured.standingFootAngleRightDegrees), try XCTUnwrap(expected.standingFootAngleRightDegrees), accuracy: 1e-9)
            XCTAssertNil(measured.standingPelvisAngleDegrees, "rear view only")
        }
    }

    /// The synthetic body is built on the spec's scale formula: ankle→nose is 0.94 of height.
    func testTheCalibrationGivesTheSpecScale() throws {
        let run = try makeRun()
        let calibration = try XCTUnwrap(calibrate(run.standingFrames).0)
        let heightPixels = calibration.ankleToNosePixels / 0.94
        XCTAssertEqual(1.75 / heightPixels, run.truth.metersPerPixel, accuracy: 1e-9)
    }

    /// A raised heel keypoint gives a non-zero standing foot angle, which S9 must later subtract.
    func testStandingFootAngleWithARaisedHeelKeypoint() throws {
        let run = try makeRun { $0.heelKeypointLiftMeters = 0.02 }
        let measured = try XCTUnwrap(calibrate(run.standingFrames).0)
        let expected = try XCTUnwrap(run.standingCalibration.standingFootAngleRightDegrees)
        XCTAssertLessThan(expected, -1, "toe lower than the heel keypoint")
        XCTAssertEqual(try XCTUnwrap(measured.standingFootAngleRightDegrees), expected, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(measured.standingFootAngleLeftDegrees), expected, accuracy: 1e-9)
    }

    func testWithoutFootKeypointsThereAreNoFootAngles() throws {
        let run = try makeRun { $0.includeFootKeypoints = false }
        let measured = try XCTUnwrap(calibrate(run.standingFrames).0)
        XCTAssertNil(measured.standingFootAngleLeftDegrees)
        XCTAssertNil(measured.standingFootAngleRightDegrees)
        XCTAssertEqual(measured.ankleToNosePixels, run.standingCalibration.ankleToNosePixels, accuracy: 1e-9)
    }

    /// A rolled phone and a yawed camera: lengths are unchanged by roll, and the foot angle is measured against
    /// gravity, so it stays 0.
    func testRolledAndYawedCameras() throws {
        let rolled = try makeRun { $0.cameraRollDegrees = 6 }
        let measured = try XCTUnwrap(calibrate(rolled.standingFrames, gravityDown: rolled.capture.gravityDown).0)
        XCTAssertEqual(measured.ankleToNosePixels, rolled.standingCalibration.ankleToNosePixels, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(measured.standingFootAngleRightDegrees), 0, accuracy: 1e-9)

        let yawed = try makeRun { $0.cameraYawDegrees = 12 }
        let fromYawed = try XCTUnwrap(calibrate(yawed.standingFrames).0)
        XCTAssertEqual(fromYawed.ankleToNosePixels, yawed.standingCalibration.ankleToNosePixels, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(fromYawed.legLengthPixels), try XCTUnwrap(yawed.standingCalibration.legLengthPixels), accuracy: 1e-9)
    }

    /// With realistic detector noise (2.5 px, more on the far side) the per-joint median over the second brings
    /// the lengths to within 1 px (0.2 %) of the exact calibration. Tolerances: 1 px on lengths.
    func testNoisyStandingFramesStillGiveTheCalibrationToWithinAPixel() throws {
        for seed in [1 as UInt64, 2, 3] {
            let run = try makeRun {
                $0.keypointNoisePixels = 2.5
                $0.farSideNoiseMultiplier = 1.5
                $0.confidenceJitter = 0.05
                $0.jointDropoutProbability = 0.02
                $0.seed = seed
            }
            let measured = try XCTUnwrap(calibrate(run.standingFrames).0, "seed \(seed)")
            XCTAssertEqual(measured.ankleToNosePixels, run.standingCalibration.ankleToNosePixels, accuracy: 1.0, "seed \(seed)")
            XCTAssertEqual(try XCTUnwrap(measured.legLengthPixels), try XCTUnwrap(run.standingCalibration.legLengthPixels), accuracy: 1.0, "seed \(seed)")
        }
    }

    func testProgressRisesToOneAndLessThanASecondIsNotEnough() throws {
        let run = try makeRun { $0.fps = 60 }
        let (calibration, progress) = calibrate(Array(run.standingFrames.prefix(59)))
        XCTAssertNil(calibration, "59 of 60 frames cover less than a second")
        var previous = -1.0
        for step in progress {
            guard case .collecting(let fraction) = step else { return XCTFail("completed early") }
            XCTAssertGreaterThanOrEqual(fraction, previous)
            XCTAssertLessThan(fraction, 1)
            previous = fraction
        }
        XCTAssertEqual(previous, 59.0 / 60, accuracy: 1e-9)
    }

    /// Movement of more than 2 % of body height restarts the run of still frames.
    func testMovementRestartsTheCalibration() throws {
        let h = 594.0
        func pose(_ index: Int, shiftedBy dx: Double) -> PoseFrame {
            TestFigure.standing(bodyHeight: h, hip: Vector2(x: 960 + dx, y: 540), index: index, timestamp: Double(index) / 15)
        }
        var calibrator = StandingCalibrator()
        for index in 0..<10 { _ = calibrator.add(pose(index, shiftedBy: 0), gravityDown: .imageDown) }
        XCTAssertEqual(calibrator.stableFrames.count, 10)
        // Within tolerance (0.02 · 594 = 11.9 px): still the same run.
        _ = calibrator.add(pose(10, shiftedBy: 11), gravityDown: .imageDown)
        XCTAssertEqual(calibrator.stableFrames.count, 11)
        // A step sideways (more than 2 % of body height): the run starts again from this frame.
        guard case .collecting(let fraction) = calibrator.add(pose(11, shiftedBy: 40), gravityDown: .imageDown) else { return XCTFail("should restart") }
        XCTAssertEqual(fraction, 0)
        XCTAssertEqual(calibrator.stableFrames.count, 1)
        var result: StandingCalibration?
        for index in 12..<40 {
            if case .complete(let calibration) = calibrator.add(pose(index, shiftedBy: 40), gravityDown: .imageDown) {
                result = calibration
                XCTAssertEqual(index, 25, "15 still frames at 15 per second cover one second")
                break
            }
        }
        // The test figure's nose is 0.05 h ahead of its ankles, and ankle→nose is the straight-line distance.
        XCTAssertEqual(try XCTUnwrap(result).ankleToNosePixels, ((0.94 * h) * (0.94 * h) + (0.05 * h) * (0.05 * h)).squareRoot(), accuracy: 1e-9)
    }

    /// One frame without a head is a detector hiccup and is skipped; a gap longer than 0.25 s, or a timestamp
    /// that does not advance, restarts the run.
    func testHiccupsAreSkippedButLongGapsAndTimeGoingBackwardsRestartTheRun() {
        XCTAssertEqual(StandingCalibrator.Configuration().maximumGapSeconds, 0.25)
        func headless(_ index: Int, at time: TimeInterval) -> PoseFrame {
            var pose = TestFigure.standing(bodyHeight: 594, index: index, timestamp: time)
            for joint in [JointName.nose, .leftEye, .rightEye, .leftEar, .rightEar] { pose.joints[joint] = nil }
            return pose
        }
        var calibrator = StandingCalibrator()
        _ = calibrator.add(TestFigure.standing(bodyHeight: 594, index: 0, timestamp: 0), gravityDown: .imageDown)
        _ = calibrator.add(TestFigure.standing(bodyHeight: 594, index: 1, timestamp: 0.1), gravityDown: .imageDown)
        XCTAssertEqual(calibrator.stableFrames.count, 2)
        // A hiccup 0.1 s after the last good frame: skipped, progress kept.
        XCTAssertEqual(calibrator.add(headless(2, at: 0.2), gravityDown: .imageDown), .collecting(0.2))
        XCTAssertEqual(calibrator.stableFrames.count, 2)
        // Still headless 0.3 s after the last good frame: the runner is no longer standing there.
        XCTAssertEqual(calibrator.add(headless(3, at: 0.4), gravityDown: .imageDown), .collecting(0))
        XCTAssertEqual(calibrator.stableFrames.count, 0)
        _ = calibrator.add(TestFigure.standing(bodyHeight: 594, index: 4, timestamp: 0.5), gravityDown: .imageDown)
        _ = calibrator.add(TestFigure.standing(bodyHeight: 594, index: 5, timestamp: 0.45), gravityDown: .imageDown)
        XCTAssertEqual(calibrator.stableFrames.count, 1, "a timestamp that does not advance starts a new run")
        // With nothing collected, an unmeasurable frame reports no progress.
        calibrator.reset()
        XCTAssertEqual(calibrator.stableFrames.count, 0)
        XCTAssertEqual(calibrator.add(headless(6, at: 0.6), gravityDown: .imageDown), .collecting(0))
    }

    func testAFewFastFramesAreNotACalibration() {
        var configuration = StandingCalibrator.Configuration()
        configuration.stableDurationSeconds = 0.01
        var calibrator = StandingCalibrator(configuration: configuration)
        for index in 0..<4 {
            let step = calibrator.add(TestFigure.standing(bodyHeight: 594, index: index, timestamp: Double(index) / 240), gravityDown: .imageDown)
            guard case .collecting(let fraction) = step else { return XCTFail("needs at least five frames") }
            XCTAssertLessThan(fraction, 1)
        }
        guard case .complete = calibrator.add(TestFigure.standing(bodyHeight: 594, index: 4, timestamp: 4.0 / 240), gravityDown: .imageDown) else {
            return XCTFail("five frames are enough")
        }
    }

    func testBatchCalibrationNeedsTheNoseAndAnAnkle() {
        XCTAssertNil(StandingCalibrator.calibration(from: [], gravityDown: .imageDown))
        var pose = TestFigure.standing(bodyHeight: 594)
        pose.joints[.nose] = nil
        XCTAssertNil(StandingCalibrator.calibration(from: [pose], gravityDown: .imageDown))
        var oneAnkle = TestFigure.standing(bodyHeight: 594)
        oneAnkle.joints[.leftAnkle] = nil
        XCTAssertNotNil(StandingCalibrator.calibration(from: [oneAnkle], gravityDown: .imageDown))
    }
}
