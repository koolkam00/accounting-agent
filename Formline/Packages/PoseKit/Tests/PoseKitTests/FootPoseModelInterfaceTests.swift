import Core
import TestSupport
import XCTest
@testable import PoseKit

final class UnavailableFootKeypointProviderTests: XCTestCase {
    /// The MVP default: never available, no identifier, returns nothing — even for a frame that carries feet.
    func testIsNeverAvailableAndReturnsNothing() async throws {
        let provider = UnavailableFootKeypointProvider()
        XCTAssertFalse(provider.isAvailable)
        XCTAssertNil(provider.modelIdentifier)
        let run = try Runs.treadmill(fps: 60, seconds: 0.2)
        let pose = try XCTUnwrap(run.track.frames.first)
        XCTAssertFalse(pose.footJoints.isEmpty)
        let frame = VideoFrame(index: pose.index, timestamp: pose.timestamp, size: run.track.imageSize, payload: .syntheticPose(pose))
        let keypoints = try await provider.footKeypoints(in: frame, body: pose.bodyOnly)
        XCTAssertEqual(keypoints, [:])
    }
}

/// The documented FootPose model interface (version 1): which models are accepted, and how their output is read.
/// The Core ML adapter only compiles on iOS; these rules run everywhere.
final class FootPoseModelInterfaceTests: XCTestCase {
    private typealias Feature = FootPoseModelSignature.Feature

    private func signature(inputs: [Feature] = [Feature(name: "image", kind: .image(width: 192, height: 192))],
                           outputs: [Feature] = [Feature(name: "keypoints", kind: .multiArray(shape: [3, 3]))]) -> FootPoseModelSignature {
        FootPoseModelSignature(inputs: inputs, outputs: outputs)
    }

    func testTheDocumentedInterfaceIsAccepted() {
        XCTAssertEqual(FootPoseModelInterface.mismatches(in: signature()), [])
        XCTAssertTrue(FootPoseModelInterface.conforms(signature()))
        // A batch dimension, another input size and extra outputs are all fine.
        let variant = signature(inputs: [Feature(name: "image", kind: .image(width: 256, height: 320))],
                                outputs: [Feature(name: "heatmaps", kind: .multiArray(shape: [3, 48, 48])),
                                          Feature(name: "keypoints", kind: .multiArray(shape: [1, 1, 3, 3]))])
        XCTAssertTrue(FootPoseModelInterface.conforms(variant))
        XCTAssertEqual(FootPoseModelInterface.version, 1)
        XCTAssertEqual(FootPoseModelInterface.imageInputName, "image")
        XCTAssertEqual(FootPoseModelInterface.keypointsOutputName, "keypoints")
        XCTAssertEqual(FootPoseModelInterface.keypointOrder, [.heel, .bigToe, .smallToe])
    }

    /// "if absent or its inputs/outputs do not match the documented expected interface, `isAvailable` is false".
    func testModelsThatDoNotMatchAreRejectedWithTheReason() {
        typealias Mismatch = FootPoseModelInterface.Mismatch
        let cases: [(FootPoseModelSignature, [Mismatch])] = [
            (signature(inputs: []), [.missingImageInput]),
            (signature(inputs: [Feature(name: "input_1", kind: .image(width: 192, height: 192))]),
             [.missingImageInput, .unexpectedInputs(["input_1"])]),
            (signature(inputs: [Feature(name: "image", kind: .multiArray(shape: [3, 192, 192]))]), [.imageInputNotAnImage]),
            (signature(inputs: [Feature(name: "image", kind: .image(width: 0, height: 0))]), [.imageInputNotAnImage]),
            (signature(inputs: [Feature(name: "image", kind: .image(width: 192, height: 192)), Feature(name: "side", kind: .other),
                                Feature(name: "scale", kind: .other)]), [.unexpectedInputs(["scale", "side"])]),
            (signature(outputs: []), [.missingKeypointsOutput]),
            (signature(outputs: [Feature(name: "output", kind: .multiArray(shape: [3, 3]))]), [.missingKeypointsOutput]),
            (signature(outputs: [Feature(name: "keypoints", kind: .multiArray(shape: [6, 3]))]), [.keypointsShape([6, 3])]),
            (signature(outputs: [Feature(name: "keypoints", kind: .multiArray(shape: [3, 2]))]), [.keypointsShape([3, 2])]),
            (signature(outputs: [Feature(name: "keypoints", kind: .multiArray(shape: [9]))]), [.keypointsShape([9])]),
            (signature(outputs: [Feature(name: "keypoints", kind: .multiArray(shape: [2, 3, 3]))]), [.keypointsShape([2, 3, 3])]),
            (signature(outputs: [Feature(name: "keypoints", kind: .multiArray(shape: []))]), [.keypointsShape([])]),
            (signature(outputs: [Feature(name: "keypoints", kind: .image(width: 3, height: 3))]), [.keypointsShape([])]),
            (FootPoseModelSignature(inputs: [], outputs: []), [.missingImageInput, .missingKeypointsOutput]),
        ]
        for (index, entry) in cases.enumerated() {
            XCTAssertEqual(FootPoseModelInterface.mismatches(in: entry.0), entry.1, "case \(index)")
            XCTAssertFalse(FootPoseModelInterface.conforms(entry.0), "case \(index)")
        }
    }

    func testKeypointsShape() {
        XCTAssertTrue(FootPoseModelInterface.isKeypointsShape([3, 3]))
        XCTAssertTrue(FootPoseModelInterface.isKeypointsShape([1, 3, 3]))
        XCTAssertFalse(FootPoseModelInterface.isKeypointsShape([3, 3, 1]))
        XCTAssertFalse(FootPoseModelInterface.isKeypointsShape([3]))
        XCTAssertFalse(FootPoseModelInterface.isKeypointsShape([]))
        XCTAssertFalse(FootPoseModelInterface.isKeypointsShape([0, 3, 3]))
    }

    /// `AnalysisVersion.poseModel` reads e.g. "vision-body-2d+footpose-1".
    func testModelIdentifier() {
        XCTAssertEqual(FootPoseModelInterface.modelIdentifier(versionString: nil), "footpose-1")
        XCTAssertEqual(FootPoseModelInterface.modelIdentifier(versionString: ""), "footpose-1")
        XCTAssertEqual(FootPoseModelInterface.modelIdentifier(versionString: "2.1"), "footpose-2.1")
        XCTAssertEqual(FootPoseModelInterface.modelIdentifier(versionString: " 3 beta+x "), "footpose-3betax")
        XCTAssertEqual(FootPoseModelInterface.modelIdentifier(versionString: " + "), "footpose-1")
    }

    // MARK: Reading the output

    private let crop = FootPoseCrop(minX: 100, minY: 600, width: 200, height: 200)

    func testOutputIsReadRowByRowIntoUprightPixels() {
        let values: [Double] = [
            0.25, 0.75, 0.9,      // heel
            0.80, 0.90, 0.7,      // big toe
            0.70, 0.95, 0.6,      // small toe
        ]
        let left = FootPoseModelInterface.keypoints(from: values, side: .left, crop: crop)
        XCTAssertEqual(left, [
            .leftHeel: Keypoint(x: 150, y: 750, confidence: 0.9),
            .leftBigToe: Keypoint(x: 260, y: 780, confidence: 0.7),
            .leftSmallToe: Keypoint(x: 240, y: 790, confidence: 0.6),
        ])
        let right = FootPoseModelInterface.keypoints(from: values, side: .right, crop: crop)
        XCTAssertEqual(Set(right.keys), [.rightHeel, .rightBigToe, .rightSmallToe])
        XCTAssertEqual(right[.rightHeel], left[.leftHeel])
        XCTAssertTrue(left.keys.allSatisfy(\.isFootModelJoint))
    }

    func testUnusableOutputValuesAreLeftOut() {
        let values: [Double] = [
            0.25, 0.75, 0,        // heel: confidence 0 = not found
            .nan, 0.90, 0.7,      // big toe: not a number
            0.70, 0.95, 4,        // small toe: confidence capped at 1
        ]
        XCTAssertEqual(FootPoseModelInterface.keypoints(from: values, side: .left, crop: crop),
                       [.leftSmallToe: Keypoint(x: 240, y: 790, confidence: 1)])
        XCTAssertEqual(FootPoseModelInterface.keypoints(from: [], side: .left, crop: crop), [:])
        XCTAssertEqual(FootPoseModelInterface.keypoints(from: [Double](repeating: 0.5, count: 18), side: .left, crop: crop), [:])
        XCTAssertEqual(FootPoseModelInterface.keypoints(from: [Double](repeating: 0.5, count: 8), side: .left, crop: crop), [:])
    }

    // MARK: The crop

    private func body(knee: Vector2, ankle: Vector2, side: BodySide = .right, confidence: Double = 0.9) -> PoseFrame {
        PoseFrame(index: 0, timestamp: 0, joints: [
            .knee(side): Keypoint(x: knee.x, y: knee.y, confidence: confidence),
            .ankle(side): Keypoint(x: ankle.x, y: ankle.y, confidence: confidence),
        ])
    }

    /// "a square centred on that foot's ankle, 2 shank lengths on a side".
    func testCropIsASquareAroundTheAnkleTwoShanksWide() throws {
        let size = PixelSize(width: 1920, height: 1080)
        let pose = body(knee: Vector2(x: 900, y: 600), ankle: Vector2(x: 900, y: 700))      // shank 100 px
        let crop = try XCTUnwrap(FootPoseCrop.region(for: pose, side: .right, imageSize: size))
        XCTAssertEqual(crop, FootPoseCrop(minX: 800, minY: 600, width: 200, height: 200))
        XCTAssertEqual(crop.pixel(normalizedX: 0.5, normalizedY: 0.5), Vector2(x: 900, y: 700), "the ankle is in the middle")
        XCTAssertEqual(crop.pixel(normalizedX: 0, normalizedY: 0), Vector2(x: 800, y: 600), "normalised origin = top-left of the crop")
        XCTAssertEqual(FootPoseCrop.sideInShankLengths, 2)
        // The other leg has no joints: no crop for it.
        XCTAssertNil(FootPoseCrop.region(for: pose, side: .left, imageSize: size))
        // A knee or ankle the detector is not sure of does not place a crop.
        XCTAssertNil(FootPoseCrop.region(for: body(knee: Vector2(x: 900, y: 600), ankle: Vector2(x: 900, y: 700), confidence: 0.2), side: .right, imageSize: size))
        XCTAssertNil(FootPoseCrop.region(for: body(knee: Vector2(x: 900, y: 700), ankle: Vector2(x: 900, y: 700)), side: .right, imageSize: size), "no shank length")
        XCTAssertNil(FootPoseCrop.region(for: pose, side: .right, imageSize: PixelSize(width: 0, height: 1080)))
    }

    /// Near an edge the square is moved back inside the picture (it stays square); only a crop larger than the
    /// picture is cut down.
    func testCropStaysInsideThePicture() throws {
        let size = PixelSize(width: 1920, height: 1080)
        let nearCorner = try XCTUnwrap(FootPoseCrop.region(for: body(knee: Vector2(x: 1880, y: 950), ankle: Vector2(x: 1880, y: 1050)), side: .right, imageSize: size))
        XCTAssertEqual(nearCorner, FootPoseCrop(minX: 1720, minY: 880, width: 200, height: 200))
        let nearOrigin = try XCTUnwrap(FootPoseCrop.region(for: body(knee: Vector2(x: 30, y: 120), ankle: Vector2(x: 30, y: 20)), side: .right, imageSize: size))
        XCTAssertEqual(nearOrigin, FootPoseCrop(minX: 0, minY: 0, width: 200, height: 200))
        // A shank of 600 px wants a 1200 px square: taller than the picture.
        let huge = try XCTUnwrap(FootPoseCrop.region(for: body(knee: Vector2(x: 960, y: 100), ankle: Vector2(x: 960, y: 700)), side: .right, imageSize: size))
        XCTAssertEqual(huge, FootPoseCrop(minX: 360, minY: 0, width: 1200, height: 1080))
    }

    /// Vision wants the region normalised with the origin at the BOTTOM-left, and refuses anything outside 0…1.
    func testVisionRegionOfInterestIsNormalisedBottomLeftAndInsideTheUnitSquare() throws {
        let size = PixelSize(width: 1920, height: 1080)
        let crop = FootPoseCrop(minX: 480, minY: 810, width: 480, height: 270)       // bottom edge of the picture
        let region = crop.visionRegionOfInterest(in: size)
        XCTAssertEqual(region.x, 0.25, accuracy: 1e-12)
        XCTAssertEqual(region.y, 0, accuracy: 1e-12, "the bottom of the picture is y = 0 for Vision")
        XCTAssertEqual(region.width, 0.25, accuracy: 1e-12)
        XCTAssertEqual(region.height, 0.25, accuracy: 1e-12)
        let top = FootPoseCrop(minX: 0, minY: 0, width: 192, height: 108).visionRegionOfInterest(in: size)
        XCTAssertEqual(top.y, 0.9, accuracy: 1e-12, "the top of the picture is y = 1 − height for Vision")

        // Never outside the unit square, whatever the crop: every runner frame of a clip, both feet, plus rogue crops.
        let run = try Runs.outdoor()
        var crops: [FootPoseCrop] = [FootPoseCrop(minX: -50, minY: -50, width: 5000, height: 5000),
                                     FootPoseCrop(minX: 1900, minY: 1070, width: 300, height: 300)]
        for frame in run.track.frames {
            for side in BodySide.allCases {
                if let crop = FootPoseCrop.region(for: frame, side: side, imageSize: size) { crops.append(crop) }
            }
        }
        XCTAssertGreaterThan(crops.count, 500)
        for crop in crops {
            let region = crop.visionRegionOfInterest(in: size)
            XCTAssertGreaterThanOrEqual(region.x, 0)
            XCTAssertGreaterThanOrEqual(region.y, 0)
            XCTAssertLessThanOrEqual(region.x + region.width, 1)
            XCTAssertLessThanOrEqual(region.y + region.height, 1)
            XCTAssertGreaterThan(region.width, 0)
            XCTAssertGreaterThan(region.height, 0)
        }
        let degenerate = crop.visionRegionOfInterest(in: PixelSize(width: 0, height: 0))
        XCTAssertEqual([degenerate.x, degenerate.y, degenerate.width, degenerate.height], [0, 0, 1, 1])
    }

    /// The crop really holds the foot: on the synthetic runner the heel and both toes of each foot fall inside
    /// that foot's crop in every frame, so a model reading it can report them.
    func testCropContainsTheSyntheticRunnersFoot() throws {
        let run = try Runs.treadmill(fps: 60, seconds: 3, noise: 0)
        var checked = 0
        for frame in run.track.frames {
            for side in BodySide.allCases {
                guard let crop = FootPoseCrop.region(for: frame, side: side, imageSize: run.track.imageSize) else { continue }
                let box = PoseBounds(minX: crop.minX, minY: crop.minY, maxX: crop.minX + crop.width, maxY: crop.minY + crop.height)
                for joint in [JointName.heel(side), .bigToe(side), .smallToe(side)] {
                    let position = try XCTUnwrap(frame.position(joint))
                    XCTAssertTrue(box.contains(position), "\(joint) in frame \(frame.index)")
                    checked += 1
                }
            }
        }
        XCTAssertGreaterThan(checked, 900)
    }
}
