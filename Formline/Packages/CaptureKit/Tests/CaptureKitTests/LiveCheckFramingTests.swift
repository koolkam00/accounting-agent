import Core
import XCTest
@testable import CaptureKit

/// Every check about the runner in the picture, at its thresholds.
final class LiveCheckFramingTests: XCTestCase {
    private let evaluator = LiveCheckEvaluator()
    private let frame = TestFigure.frame

    private func input(environment: CaptureEnvironment = .treadmill, pose: PoseFrame?, _ change: (inout LiveCheckInput) -> Void = { _ in }) -> LiveCheckInput {
        var input = LiveCheckInput.ideal(environment: environment)
        input.pose = pose
        input.peopleCount = pose == nil ? 0 : 1
        change(&input)
        return input
    }

    // MARK: Runner visible

    func testNobodyInThePictureFailsRunnerVisibleAndLeavesTheOtherFramingChecksUnknown() {
        let results = evaluator.evaluate(input(pose: nil))
        XCTAssertEqual(results[.runnerVisible]?.state, .fail)
        XCTAssertEqual(results[.runnerVisible]?.hint, "Step into the picture.")
        for id in [LiveCheckID.singlePerson, .runnerInFrame, .runnerSize, .cameraAngle, .lensHeight] {
            XCTAssertEqual(results[id]?.state, .unknown, "\(id)")
        }
    }

    /// A detection counts as a person from 8 joints at confidence ≥ 0.3.
    func testAPersonNeedsEightConfidentJoints() {
        var pose = TestFigure.standing(heightShare: 0.55)
        let kept: [JointName] = [.nose, .neck, .root, .leftHip, .rightHip, .leftKnee, .rightKnee, .leftAnkle]
        for joint in JointName.allCases where !kept.contains(joint) {
            pose.joints[joint]?.confidence = 0.29
        }
        XCTAssertEqual(evaluator.state(.runnerVisible, input(pose: pose)), .pass)
        pose.joints[.leftAnkle]?.confidence = 0.29
        XCTAssertEqual(evaluator.state(.runnerVisible, input(pose: pose)), .fail, "seven confident joints are not a person")
        pose.joints[.leftAnkle]?.confidence = 0.3
        XCTAssertEqual(evaluator.state(.runnerVisible, input(pose: pose)), .pass, "the confidence floor itself counts")
    }

    // MARK: One person

    func testOnePersonPassesMoreWarnsAndNeverBlocks() {
        let pose = TestFigure.standing(heightShare: 0.55)
        XCTAssertEqual(evaluator.state(.singlePerson, input(pose: pose) { $0.peopleCount = 1 }), .pass)
        let crowded = evaluator.evaluate(input(pose: pose) { $0.peopleCount = 2 })[.singlePerson]
        XCTAssertEqual(crowded?.state, .warn)
        XCTAssertEqual(crowded?.blocksCapture, false)
        XCTAssertEqual(evaluator.state(.singlePerson, input(pose: nil)), .unknown)
    }

    // MARK: Runner fully in frame

    /// Task rule: "runner fully in frame (head and feet inside the margins)". The margin is 3 % of the picture;
    /// the head top is 0.08 body heights above the nose, the soles 0.06 below the ankle.
    func testHeadAndFeetMustClearTheMargins() {
        let h = 594.0
        let margin = 0.03 * frame.height
        // Head top exactly on the top margin: nose y = margin + 0.08 h, and the hip is 0.45 h below the nose.
        func figure(headTopAt y: Double) -> PoseFrame {
            TestFigure.standing(bodyHeight: h, hip: Vector2(x: frame.width / 2, y: y + 0.08 * h + 0.45 * h))
        }
        XCTAssertEqual(evaluator.state(.runnerInFrame, input(pose: figure(headTopAt: margin + 0.5))), .pass)
        let cut = evaluator.evaluate(input(pose: figure(headTopAt: margin - 0.5)))[.runnerInFrame]
        XCTAssertEqual(cut?.state, .fail)
        XCTAssertEqual(cut?.message, "Your head is out of the picture.")

        // Soles exactly on the bottom margin: ankle y = H − margin − 0.06 h, and the hip is 0.49 h above the ankle.
        func figure(solesAt y: Double) -> PoseFrame {
            TestFigure.standing(bodyHeight: h, hip: Vector2(x: frame.width / 2, y: y - 0.06 * h - 0.49 * h))
        }
        XCTAssertEqual(evaluator.state(.runnerInFrame, input(pose: figure(solesAt: frame.height - margin - 0.5))), .pass)
        let feet = evaluator.evaluate(input(pose: figure(solesAt: frame.height - margin + 0.5)))[.runnerInFrame]
        XCTAssertEqual(feet?.state, .fail)
        XCTAssertEqual(feet?.message, "Your feet are out of the picture.")
        XCTAssertEqual(feet?.hint, "Step back until your feet are in the picture.")
    }

    func testAMissingHeadOrMissingAnklesCountsAsCutOff() {
        var headless = TestFigure.standing(heightShare: 0.55)
        for joint in [JointName.nose, .leftEye, .rightEye, .leftEar, .rightEar] { headless.joints[joint] = nil }
        XCTAssertEqual(evaluator.evaluate(input(pose: headless))[.runnerInFrame]?.message, "Your head is out of the picture.")
        var footless = TestFigure.standing(heightShare: 0.55)
        footless.joints[.leftAnkle] = nil
        footless.joints[.rightAnkle]?.confidence = 0.1
        XCTAssertEqual(evaluator.evaluate(input(pose: footless))[.runnerInFrame]?.message, "Your feet are out of the picture.")
        // One ankle is enough.
        var oneAnkle = TestFigure.standing(heightShare: 0.55)
        oneAnkle.joints[.leftAnkle] = nil
        XCTAssertEqual(evaluator.state(.runnerInFrame, input(pose: oneAnkle)), .pass)
    }

    func testEveryJointMustClearTheSideMargins() {
        let h = 594.0
        let margin = 0.03 * frame.width
        // The nose leads the hips by 0.05 h when facing right, so it is the rightmost joint.
        let inside = TestFigure.standing(bodyHeight: h, hip: Vector2(x: frame.width - margin - 0.05 * h - 1, y: frame.height / 2))
        XCTAssertEqual(evaluator.state(.runnerInFrame, input(pose: inside)), .pass)
        let outside = TestFigure.standing(bodyHeight: h, hip: Vector2(x: frame.width - margin - 0.05 * h + 1, y: frame.height / 2))
        let result = evaluator.evaluate(input(pose: outside))[.runnerInFrame]
        XCTAssertEqual(result?.state, .fail)
        XCTAssertEqual(result?.hint, "Move to the middle of the picture.")
    }

    // MARK: Runner size

    /// Task rule: "runner size in frame (ranges per environment)". Treadmill: pass 0.45…0.80, usable 0.33…0.88.
    func testRunnerSizeRangesOnATreadmill() {
        let expectations: [(Double, LiveCheckState, String)] = [
            (0.329, .fail, "You are too small in the picture."), (0.331, .warn, "You look a little small in the picture."),
            (0.449, .warn, "You look a little small in the picture."), (0.451, .pass, "Good distance."),
            (0.799, .pass, "Good distance."), (0.801, .warn, "You fill most of the picture."),
            (0.879, .warn, "You fill most of the picture."), (0.881, .fail, "You are too close to the camera."),
        ]
        for (share, state, message) in expectations {
            let result = evaluator.evaluate(input(environment: .treadmill, pose: TestFigure.standing(heightShare: share)))[.runnerSize]
            XCTAssertEqual(result?.state, state, "share \(share)")
            XCTAssertEqual(result?.message, message, "share \(share)")
        }
    }

    /// Outdoor: pass 0.28…0.60, usable 0.20…0.75 (the picture must also hold several steps of travel).
    func testRunnerSizeRangesOutdoors() {
        let expectations: [(Double, LiveCheckState)] = [
            (0.199, .fail), (0.201, .warn), (0.279, .warn), (0.281, .pass), (0.599, .pass), (0.601, .warn), (0.749, .warn), (0.751, .fail),
        ]
        for (share, state) in expectations {
            XCTAssertEqual(evaluator.state(.runnerSize, input(environment: .outdoor, pose: TestFigure.standing(heightShare: share))), state, "share \(share)")
        }
        // The same runner is judged differently in the two environments.
        let pose = TestFigure.standing(heightShare: 0.30)
        XCTAssertEqual(evaluator.state(.runnerSize, input(environment: .outdoor, pose: pose)), .pass)
        XCTAssertEqual(evaluator.state(.runnerSize, input(environment: .treadmill, pose: pose)), .fail)
    }

    // MARK: Camera angle

    /// Task rule: "camera angle (side view: perpendicular — judged from apparent shoulder and hip separation
    /// relative to torso length)". Pass up to 8°, warn up to 20°, fail beyond.
    func testCameraAngleThresholds() {
        let expectations: [(Double, LiveCheckState)] = [(0, .pass), (7.9, .pass), (8.1, .warn), (19.9, .warn), (20.1, .fail), (-12, .warn), (45, .fail)]
        for (yaw, state) in expectations {
            let pose = TestFigure.standing(heightShare: 0.55, yawDegrees: yaw)
            XCTAssertEqual(evaluator.state(.cameraAngle, input(pose: pose)), state, "yaw \(yaw)")
        }
        let off = evaluator.evaluate(input(pose: TestFigure.standing(heightShare: 0.55, yawDegrees: 30)))[.cameraAngle]
        XCTAssertEqual(off?.hint, "Stand side-on, and turn the phone to face your path squarely.")
        XCTAssertEqual(off?.blocksCapture, true)
    }

    func testCameraAngleIsUnknownWithoutShouldersAndHipsAndForTheRearView() {
        var pose = TestFigure.standing(heightShare: 0.55, yawDegrees: 30)
        for joint in [JointName.leftShoulder, .rightShoulder, .leftHip, .rightHip] { pose.joints[joint]?.confidence = 0.1 }
        XCTAssertEqual(evaluator.state(.cameraAngle, input(pose: pose)), .unknown)
        // Rear view is v1.1: its "directly behind" check does not exist yet, so nothing is claimed.
        let rear = evaluator.evaluate(input(pose: TestFigure.standing(heightShare: 0.55)) { $0.view = .rear })[.cameraAngle]
        XCTAssertEqual(rear?.state, .unknown)
        XCTAssertEqual(rear?.message, "Camera angle is not checked for this view.")
    }

    /// A rolled phone must not read as yaw: "horizontal" is perpendicular to gravity.
    func testCameraAngleUsesGravityNotTheImageAxes() {
        let roll = 6.0
        let upright = TestFigure.standing(heightShare: 0.55, yawDegrees: 0)
        let centre = Vector2(x: frame.width / 2, y: frame.height / 2)
        let r = roll * Double.pi / 180
        var rolled = upright
        for (joint, keypoint) in upright.joints {
            let d = keypoint.position - centre
            rolled.joints[joint] = Keypoint(x: centre.x + d.x * cos(r) - d.y * sin(r), y: centre.y + d.x * sin(r) + d.y * cos(r), confidence: keypoint.confidence)
        }
        let estimator = PerpendicularityEstimator()
        let withGravity = estimator.estimate(pose: rolled, gravityDown: MotionSample.held(rollDegrees: roll).gravityDown ?? .imageDown)
        XCTAssertEqual(withGravity?.yawDegrees ?? .nan, 0, accuracy: 1e-9)
        XCTAssertEqual(evaluator.state(.cameraAngle, input(pose: rolled) { $0.motion = .held(rollDegrees: roll) }), .pass)
    }

    // MARK: Lens height

    /// Task rule: "lens at about hip height". With a level phone the hips of a runner filmed from hip height sit
    /// on the centre line. Pass within 0.12 body heights, warn within 0.30, fail beyond.
    func testLensHeightThresholds() {
        let h = 594.0
        func figure(hipBelowCentreBy share: Double) -> PoseFrame {
            TestFigure.standing(bodyHeight: h, hip: Vector2(x: frame.width / 2, y: frame.height / 2 + share * h))
        }
        let expectations: [(Double, LiveCheckState, String)] = [
            (0, .pass, "The lens is at hip height."), (0.119, .pass, "The lens is at hip height."),
            (0.121, .warn, "The lens is a little above hip height."), (0.299, .warn, "The lens is a little above hip height."),
            (0.301, .fail, "The lens is well above hip height."),
            (-0.119, .pass, "The lens is at hip height."), (-0.121, .warn, "The lens is a little below hip height."),
            (-0.301, .fail, "The lens is well below hip height."),
        ]
        for (share, state, message) in expectations {
            let result = evaluator.evaluate(input(pose: figure(hipBelowCentreBy: share)))[.lensHeight]
            XCTAssertEqual(result?.state, state, "offset \(share)")
            XCTAssertEqual(result?.message, message, "offset \(share)")
            XCTAssertEqual(result?.severity, .advisory)
        }
        XCTAssertEqual(evaluator.evaluate(input(pose: figure(hipBelowCentreBy: 0.35)))[.lensHeight]?.hint, "Lower the phone to hip height.")
        XCTAssertEqual(evaluator.evaluate(input(pose: figure(hipBelowCentreBy: -0.35)))[.lensHeight]?.hint, "Raise the phone to hip height.")
    }

    /// A lens tilted up by θ moves the horizon down the picture by f·tan θ; the check corrects for it when it
    /// knows the field of view, and stays silent when it does not.
    func testLensHeightCorrectsForTiltOnlyWhenTheFieldOfViewIsKnown() throws {
        let h = 594.0
        let fieldOfView = 70.0
        let focal = frame.width / 2 / tan(fieldOfView / 2 * Double.pi / 180)
        XCTAssertEqual(try XCTUnwrap(LensHeightEstimator.focalLengthPixels(frameSize: frame, fieldOfViewDegrees: fieldOfView)), focal, accuracy: 1e-9)
        let tilt = 4.0
        let shift = focal * tan(tilt * Double.pi / 180)
        // Lens truly at hip height, but looking up 4°: the hips appear `shift` pixels below the centre.
        let pose = TestFigure.standing(bodyHeight: h, hip: Vector2(x: frame.width / 2, y: frame.height / 2 + shift))
        let tilted = MotionSample.held(rollDegrees: 0, tiltDegrees: tilt)
        let offset = try XCTUnwrap(LensHeightEstimator.offsetShareOfBodyHeight(
            pose: pose, frameSize: frame, motion: tilted, fieldOfViewDegrees: fieldOfView, minimumConfidence: 0.3, maxUncorrectedTiltDegrees: 1))
        XCTAssertEqual(offset, 0, accuracy: 1e-9)
        XCTAssertEqual(evaluator.state(.lensHeight, input(pose: pose) { $0.motion = tilted }), .pass)
        XCTAssertEqual(evaluator.state(.lensHeight, input(pose: pose) { $0.motion = tilted; $0.fieldOfViewDegrees = nil }), .unknown)
        // Within a degree of level the uncorrected answer is still given.
        let nearlyLevel = MotionSample.held(rollDegrees: 0, tiltDegrees: 1)
        let centred = TestFigure.standing(bodyHeight: h)
        XCTAssertEqual(evaluator.state(.lensHeight, input(pose: centred) { $0.motion = nearlyLevel; $0.fieldOfViewDegrees = nil }), .pass)
        XCTAssertEqual(evaluator.state(.lensHeight, input(pose: centred) { $0.motion = nil }), .unknown)
    }

    func testCameraDistanceFromHeightAndFieldOfView() throws {
        let focal = frame.width / 2 / tan(35 * Double.pi / 180)
        // A 1.75 m runner 594 px tall: distance = focal · 1.75 / 594.
        let distance = try XCTUnwrap(LensHeightEstimator.distanceMeters(bodyHeightPixels: 594, runnerHeightCm: 175, frameSize: frame, fieldOfViewDegrees: 70))
        XCTAssertEqual(distance, focal * 1.75 / 594, accuracy: 1e-9)
        XCTAssertNil(LensHeightEstimator.distanceMeters(bodyHeightPixels: 594, runnerHeightCm: nil, frameSize: frame, fieldOfViewDegrees: 70))
        XCTAssertNil(LensHeightEstimator.distanceMeters(bodyHeightPixels: 594, runnerHeightCm: 175, frameSize: frame, fieldOfViewDegrees: nil))
        // A portrait picture uses its long side, the same sensor width.
        let portrait = PixelSize(width: 1080, height: 1920)
        XCTAssertEqual(try XCTUnwrap(LensHeightEstimator.focalLengthPixels(frameSize: portrait, fieldOfViewDegrees: 70)), focal, accuracy: 1e-9)
    }

    // MARK: Measuring the runner

    func testFramingMeasuresBodyHeightAlongGravity() throws {
        let pose = TestFigure.standing(bodyHeight: 600)
        let framing = RunnerFraming.measure(pose: pose, frameSize: frame, gravityDown: .imageDown, minimumConfidence: 0.3)
        XCTAssertEqual(try XCTUnwrap(framing.bodyHeightPixels), 600, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(framing.heightShareOfFrame), 600 / 1080, accuracy: 1e-12)
        XCTAssertEqual(framing.confidentJointCount, 19)
        XCTAssertEqual(try XCTUnwrap(framing.headTop).y, try XCTUnwrap(framing.head).y - 48, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(framing.soleBottom).y, try XCTUnwrap(framing.feet).y + 36, accuracy: 1e-9)
        // Upside-down "gravity" gives no height: the feet are not below the head.
        let inverted = RunnerFraming.measure(pose: pose, frameSize: frame, gravityDown: Vector2(x: 0, y: -1), minimumConfidence: 0.3)
        XCTAssertNil(inverted.bodyHeightPixels)
    }
}
