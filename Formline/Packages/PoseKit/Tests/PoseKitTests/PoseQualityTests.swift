import Core
import TestSupport
import XCTest
@testable import PoseKit

final class PoseQualityTests: XCTestCase {
    /// A hand-made upright figure: nose at y = 100, ankles at y = 500, 120 px wide.
    private func figure(confidence: Double = 0.9) -> PoseFrame {
        let points: [JointName: (Double, Double)] = [
            .nose: (300, 100), .neck: (300, 150),
            .leftShoulder: (280, 160), .rightShoulder: (320, 160),
            .leftElbow: (250, 230), .rightElbow: (350, 230),
            .leftWrist: (240, 300), .rightWrist: (360, 300),
            .root: (300, 300), .leftHip: (290, 300), .rightHip: (310, 300),
            .leftKnee: (290, 400), .rightKnee: (310, 400),
            .leftAnkle: (290, 500), .rightAnkle: (310, 500),
        ]
        return PoseFrame(index: 0, timestamp: 0, joints: points.mapValues { Keypoint(x: $0.0, y: $0.1, confidence: confidence) })
    }

    // MARK: Bounding box and counts

    func testBoundingBoxEnclosesTheConfidentBodyJoints() throws {
        var frame = figure()
        let box = try XCTUnwrap(PoseQuality.boundingBox(of: frame))
        XCTAssertEqual(box, PoseBounds(minX: 240, minY: 100, maxX: 360, maxY: 500))
        XCTAssertEqual(box.width, 120)
        XCTAssertEqual(box.height, 400)
        XCTAssertEqual(box.center, Vector2(x: 300, y: 300))
        XCTAssertTrue(box.contains(Vector2(x: 300, y: 300)))
        XCTAssertFalse(box.contains(Vector2(x: 239, y: 300)))

        // A joint the detector is not sure of does not stretch the box; nor do FootPose joints (body joints only).
        frame.joints[.rightWrist] = Keypoint(x: 900, y: 300, confidence: 0.29)
        frame.joints[.leftBigToe] = Keypoint(x: 100, y: 520, confidence: 0.95)
        frame.joints[.leftEye] = Keypoint(x: .nan, y: 90, confidence: 0.95)
        XCTAssertEqual(PoseQuality.boundingBox(of: frame), PoseBounds(minX: 240, minY: 100, maxX: 350, maxY: 500))
        // … unless they are asked for, or the confidence floor is lowered.
        XCTAssertEqual(PoseQuality.boundingBox(of: frame, joints: JointName.allCases)?.minX, 100)
        XCTAssertEqual(PoseQuality.boundingBox(of: frame, minimumConfidence: 0.2)?.maxX, 900)
    }

    func testBoundingBoxIsNilWhenNothingQualifies() {
        XCTAssertNil(PoseQuality.boundingBox(of: PoseFrame(index: 0, timestamp: 0, joints: [:])))
        XCTAssertNil(PoseQuality.boundingBox(of: figure(confidence: 0.1)))
        XCTAssertNil(PoseBounds(enclosing: []))
        XCTAssertNil(PoseBounds(enclosing: [Vector2(x: 1, y: .infinity)]))
        XCTAssertEqual(PoseBounds(minX: 5, minY: 9, maxX: 1, maxY: 2), PoseBounds(minX: 1, minY: 2, maxX: 5, maxY: 9))
    }

    func testConfidentJointCount() {
        var frame = figure()
        XCTAssertEqual(PoseQuality.confidentJointCount(in: frame), 15)
        frame.joints[.nose]?.confidence = 0.3      // exactly at the floor counts
        frame.joints[.neck]?.confidence = 0.2999
        XCTAssertEqual(PoseQuality.confidentJointCount(in: frame), 14)
        XCTAssertEqual(PoseQuality.confidentJointCount(in: frame, joints: [.nose, .neck, .leftHeel]), 1)
        XCTAssertEqual(PoseQuality.confidentJointCount(in: frame, minimumConfidence: 0.95), 0)
    }

    // MARK: Runner height

    func testRunnerHeightIsTheJointSpanAlongGravity() throws {
        let frame = figure()
        XCTAssertEqual(try XCTUnwrap(PoseQuality.runnerHeightPixels(in: frame)), 400, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(PoseQuality.shareOfFrameHeight(in: frame, imageSize: PixelSize(width: 1920, height: 1080))), 400.0 / 1080, accuracy: 1e-12)
        // The length of the gravity vector does not matter, and an unusable one falls back to image-down.
        XCTAssertEqual(try XCTUnwrap(PoseQuality.runnerHeightPixels(in: frame, gravityDown: Vector2(x: 0, y: 9.81))), 400, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(PoseQuality.runnerHeightPixels(in: frame, gravityDown: .zero)), 400, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(PoseQuality.runnerHeightPixels(in: frame, gravityDown: Vector2(x: .nan, y: 1))), 400, accuracy: 1e-9)
    }

    /// "Vertical" means along gravity, never the image axis: the same figure filmed with the phone rolled by 20°
    /// has the same height, although its image-axis bounding box is a different size.
    func testRunnerHeightFollowsGravityNotTheImageAxes() throws {
        let frame = figure()
        let roll = 20.0 * Double.pi / 180
        let center = Vector2(x: 960, y: 540)
        func rotate(_ p: Vector2) -> Vector2 {
            let d = p - center
            return Vector2(x: center.x + d.x * cos(roll) - d.y * sin(roll), y: center.y + d.x * sin(roll) + d.y * cos(roll))
        }
        let rolled = PoseFrame(index: 0, timestamp: 0, joints: frame.joints.mapValues {
            let p = rotate($0.position)
            return Keypoint(x: p.x, y: p.y, confidence: $0.confidence)
        })
        let gravity = Vector2(x: -sin(roll), y: cos(roll))        // image-down turned by the same angle
        XCTAssertEqual(try XCTUnwrap(PoseQuality.runnerHeightPixels(in: rolled, gravityDown: gravity)), 400, accuracy: 1e-9)
        XCTAssertNotEqual(try XCTUnwrap(PoseQuality.boundingBox(of: rolled)).height, 400, accuracy: 5)
        // The frame's own extent along gravity is what the share is taken of.
        let size = PixelSize(width: 1920, height: 1080)
        let extent = abs(gravity.x) * 1920 + abs(gravity.y) * 1080
        XCTAssertEqual(try XCTUnwrap(PoseQuality.shareOfFrameHeight(in: rolled, imageSize: size, gravityDown: gravity)), 400 / extent, accuracy: 1e-12)
    }

    /// With the head or the feet out of the picture the joint span is not a height, so none is given.
    func testRunnerHeightNeedsAHeadJointAndAnAnkle() {
        var noFeet = figure()
        noFeet.joints[.leftAnkle] = nil
        noFeet.joints[.rightAnkle]?.confidence = 0.1
        XCTAssertNil(PoseQuality.runnerHeightPixels(in: noFeet))
        XCTAssertNil(PoseQuality.shareOfFrameHeight(in: noFeet, imageSize: PixelSize(width: 1920, height: 1080)))

        var noHead = figure()
        noHead.joints[.nose] = nil
        noHead.joints[.neck] = nil
        XCTAssertNil(PoseQuality.runnerHeightPixels(in: noHead))

        var oneOfEach = figure()
        oneOfEach.joints[.nose] = nil
        oneOfEach.joints[.leftAnkle] = nil
        XCTAssertEqual(PoseQuality.runnerHeightPixels(in: oneOfEach), 350)       // neck (150) to right ankle (500)
        XCTAssertNil(PoseQuality.shareOfFrameHeight(in: figure(), imageSize: PixelSize(width: 0, height: 0)))
    }

    /// On the synthetic treadmill runner (1.75 m filling 55 % of a 1080 px frame = 594 px of stature) the joint
    /// span reads 88–94 % of stature, as documented: the top of the head and the soles are not keypoints.
    func testRunnerHeightOnTheSyntheticRunnerIsAboutNineTenthsOfStature() throws {
        let run = try Runs.treadmill(fps: 60, seconds: 3, noise: 0)
        let stature = 0.55 * 1080
        let median = try XCTUnwrap(PoseQuality.medianRunnerHeightPixels(in: run.track.frames, gravityDown: run.capture.gravityDown))
        XCTAssertGreaterThan(median / stature, 0.88)
        XCTAssertLessThan(median / stature, 0.94)
        let share = try XCTUnwrap(PoseQuality.medianShareOfFrameHeight(in: run.track, gravityDown: run.capture.gravityDown))
        XCTAssertEqual(share, median / 1080, accuracy: 1e-12)
        // Standing still, the span is the spec's ankle→nose-and-a-bit: at least 0.92 of stature.
        let standing = try XCTUnwrap(PoseQuality.medianRunnerHeightPixels(in: run.standingFrames))
        XCTAssertGreaterThan(standing / stature, 0.92)
        XCTAssertLessThan(standing / stature, 1.0)
        XCTAssertNil(PoseQuality.medianRunnerHeightPixels(in: []))
        let empty = PoseTrack(frames: [], nominalFPS: 60, imageSize: run.track.imageSize, hasFootKeypoints: false, source: .synthetic)
        XCTAssertNil(PoseQuality.medianShareOfFrameHeight(in: empty))
    }

    // MARK: Confidence

    func testMeanConfidenceCountsMissingJointsAsZero() throws {
        var frame = figure(confidence: 0.8)
        frame.joints[.leftKnee]?.confidence = 0.4
        frame.joints[.leftAnkle] = nil
        let leg: [JointName] = [.leftHip, .leftKnee, .leftAnkle]
        XCTAssertEqual(try XCTUnwrap(PoseQuality.meanConfidence(of: leg, in: frame)), (0.8 + 0.4 + 0) / 3, accuracy: 1e-12)
        XCTAssertEqual(PoseQuality.meanConfidence(of: [.leftHeel], in: frame), 0)
        XCTAssertNil(PoseQuality.meanConfidence(of: [], in: frame))
        // Out-of-range detector values cannot push the mean outside 0…1.
        frame.joints[.leftHip]?.confidence = 7
        frame.joints[.leftKnee]?.confidence = -3
        XCTAssertEqual(try XCTUnwrap(PoseQuality.meanConfidence(of: leg, in: frame)), 1.0 / 3, accuracy: 1e-12)
    }

    func testMeanConfidenceOverFramesIsTheMeanOfThePerFrameMeans() throws {
        let strong = figure(confidence: 0.9)
        let weak = figure(confidence: 0.3)
        let nobody = PoseFrame(index: 2, timestamp: 0.1, joints: [:])
        let joints: [JointName] = [.leftHip, .rightHip]
        XCTAssertEqual(try XCTUnwrap(PoseQuality.meanConfidence(of: joints, in: [strong, weak, nobody])), (0.9 + 0.3 + 0) / 3, accuracy: 1e-12)
        XCTAssertNil(PoseQuality.meanConfidence(of: joints, in: [PoseFrame]()))
        XCTAssertNil(PoseQuality.meanConfidence(of: [], in: [strong]))
        // The synthetic detector's settings come back out: near side 0.92, far side 0.65 at most.
        let run = try Runs.treadmill(fps: 60, seconds: 2, noise: 0)
        XCTAssertEqual(try XCTUnwrap(PoseQuality.meanConfidence(of: [.rightHip, .rightKnee, .rightAnkle], in: run.track.frames)), 0.92, accuracy: 1e-9)
        let far = try XCTUnwrap(PoseQuality.meanConfidence(of: [.leftKnee, .leftAnkle], in: run.track.frames))
        XCTAssertLessThan(far, 0.65)
        XCTAssertGreaterThan(far, 0.5)
    }

    // MARK: Leg length

    func testLegLengthIsTheMedianThighPlusShank() throws {
        let frame = figure()
        XCTAssertEqual(PoseQuality.legLengthPixels(in: [frame]), 200)            // 100 + 100, both sides
        var bent = frame
        bent.joints[.leftKnee] = Keypoint(x: 350, y: 380, confidence: 0.9)        // thigh 100, shank ≈ 134.2
        bent.joints[.rightAnkle]?.confidence = 0.1                                // right leg not measurable
        let bentLeg = 100 + (60.0 * 60 + 120 * 120).squareRoot()
        XCTAssertEqual(try XCTUnwrap(PoseQuality.legLengthPixels(in: [bent])), bentLeg, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(PoseQuality.legLengthPixels(in: [frame, bent])), 200, accuracy: 1e-9)      // median of 200, 200, 234.2
        XCTAssertNil(PoseQuality.legLengthPixels(in: []))
        XCTAssertNil(PoseQuality.legLengthPixels(in: [figure(confidence: 0.2)]))
        // The synthetic runner: thigh + shank = (0.53 − 0.039) × stature.
        let run = try Runs.treadmill(fps: 60, seconds: 2, noise: 0)
        XCTAssertEqual(try XCTUnwrap(PoseQuality.legLengthPixels(in: run.track.frames)), (0.53 - 0.039) * 0.55 * 1080, accuracy: 1.5)
    }
}
