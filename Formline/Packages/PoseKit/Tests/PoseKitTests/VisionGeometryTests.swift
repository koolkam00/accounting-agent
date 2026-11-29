import Core
import XCTest
@testable import PoseKit

/// The coordinate rules the Vision adapter relies on. The adapter itself only compiles on iOS; these run everywhere.
final class VisionGeometryTests: XCTestCase {
    private let landscape = PixelSize(width: 1920, height: 1080)
    private let portrait = PixelSize(width: 1080, height: 1920)

    /// Vision: normalised, origin bottom-left. Core: upright pixels, origin top-left, +y down.
    func testNormalisedBottomLeftPointsBecomeTopLeftPixels() {
        XCTAssertEqual(VisionGeometry.pixel(normalizedX: 0, normalizedY: 0, uprightSize: landscape), Vector2(x: 0, y: 1080), "bottom-left")
        XCTAssertEqual(VisionGeometry.pixel(normalizedX: 0, normalizedY: 1, uprightSize: landscape), Vector2(x: 0, y: 0), "top-left")
        XCTAssertEqual(VisionGeometry.pixel(normalizedX: 1, normalizedY: 1, uprightSize: landscape), Vector2(x: 1920, y: 0), "top-right")
        XCTAssertEqual(VisionGeometry.pixel(normalizedX: 0.5, normalizedY: 0.5, uprightSize: landscape), Vector2(x: 960, y: 540))
        XCTAssertEqual(VisionGeometry.pixel(normalizedX: 0.25, normalizedY: 0.75, uprightSize: portrait), Vector2(x: 270, y: 480))
    }

    /// A head is above the feet: larger normalised y (Vision) must come out as a smaller pixel y (Core).
    func testUpInVisionIsASmallerYInCore() throws {
        let head = try XCTUnwrap(VisionGeometry.keypoint(normalizedX: 0.5, normalizedY: 0.9, confidence: 0.8, uprightSize: portrait))
        let foot = try XCTUnwrap(VisionGeometry.keypoint(normalizedX: 0.5, normalizedY: 0.1, confidence: 0.8, uprightSize: portrait))
        XCTAssertLessThan(head.y, foot.y)
        XCTAssertEqual(head.x, 540, accuracy: 1e-9)
        XCTAssertEqual(head.y, 192, accuracy: 1e-9)
        XCTAssertEqual(head.confidence, 0.8)
        XCTAssertEqual(foot.y, 1728, accuracy: 1e-9)
    }

    /// Vision: "Ignore any recognized points with a confidence value of 0, because they're invalid."
    func testJointsVisionDidNotFindAreLeftOut() {
        XCTAssertNil(VisionGeometry.keypoint(normalizedX: 0, normalizedY: 0, confidence: 0, uprightSize: landscape))
        XCTAssertNil(VisionGeometry.keypoint(normalizedX: 0.4, normalizedY: 0.4, confidence: 0.09, uprightSize: landscape))
        XCTAssertNotNil(VisionGeometry.keypoint(normalizedX: 0.4, normalizedY: 0.4, confidence: 0.1, uprightSize: landscape))
        XCTAssertEqual(VisionGeometry.defaultMinimumJointConfidence, 0.1)
        // A lower floor lets faint joints through, but never a confidence of exactly 0.
        XCTAssertNotNil(VisionGeometry.keypoint(normalizedX: 0.4, normalizedY: 0.4, confidence: 0.02, uprightSize: landscape, minimumConfidence: 0))
        XCTAssertNil(VisionGeometry.keypoint(normalizedX: 0.4, normalizedY: 0.4, confidence: 0, uprightSize: landscape, minimumConfidence: 0))
        XCTAssertNil(VisionGeometry.keypoint(normalizedX: 0.4, normalizedY: 0.4, confidence: -0.5, uprightSize: landscape, minimumConfidence: -1))
    }

    func testUnusableNumbersAreLeftOutAndConfidenceIsCapped() {
        XCTAssertNil(VisionGeometry.keypoint(normalizedX: .nan, normalizedY: 0.5, confidence: 0.9, uprightSize: landscape))
        XCTAssertNil(VisionGeometry.keypoint(normalizedX: 0.5, normalizedY: .infinity, confidence: 0.9, uprightSize: landscape))
        XCTAssertNil(VisionGeometry.keypoint(normalizedX: 0.5, normalizedY: 0.5, confidence: .nan, uprightSize: landscape))
        XCTAssertNil(VisionGeometry.keypoint(normalizedX: 0.5, normalizedY: 0.5, confidence: 0.9, uprightSize: PixelSize(width: .nan, height: 100)))
        XCTAssertEqual(VisionGeometry.keypoint(normalizedX: 0.5, normalizedY: 0.5, confidence: 1.7, uprightSize: landscape)?.confidence, 1)
        // A point slightly outside the picture is reported where it is, not clamped onto the edge.
        let outside = VisionGeometry.keypoint(normalizedX: 1.01, normalizedY: -0.02, confidence: 0.9, uprightSize: landscape)
        XCTAssertEqual(outside?.x ?? .nan, 1.01 * 1920, accuracy: 1e-9)
        XCTAssertEqual(outside?.y ?? .nan, 1.02 * 1080, accuracy: 1e-9)
    }

    /// Vision's 19 joints are exactly Core's `visionJoints`, and the other six are the FootPose joints.
    func testCoreHasNineteenVisionJointsAndSixFootJoints() {
        XCTAssertEqual(JointName.visionJoints.count, 19)
        XCTAssertEqual(Set(JointName.visionJoints).count, 19)
        XCTAssertEqual(JointName.footJoints.count, 6)
        XCTAssertEqual(Set(JointName.visionJoints).union(JointName.footJoints), Set(JointName.allCases))
        XCTAssertTrue(JointName.visionJoints.allSatisfy { !$0.isFootModelJoint })
    }
}

final class PoseBufferOrientationTests: XCTestCase {
    private let landscape = PixelSize(width: 1920, height: 1080)
    private let portrait = PixelSize(width: 1080, height: 1920)

    func testUprightSizeSwapsForQuarterTurns() {
        XCTAssertEqual(PoseBufferOrientation.up.uprightSize(ofBuffer: landscape), landscape)
        XCTAssertEqual(PoseBufferOrientation.down.uprightSize(ofBuffer: landscape), landscape)
        XCTAssertEqual(PoseBufferOrientation.right.uprightSize(ofBuffer: landscape), portrait)
        XCTAssertEqual(PoseBufferOrientation.left.uprightSize(ofBuffer: landscape), portrait)
        XCTAssertEqual(PoseBufferOrientation.allCases.filter(\.swapsDimensions), [.right, .left])
    }

    /// A buffer of the frame's own shape is upright; a buffer on its side is the back camera's portrait layout
    /// (`.right`) unless the source says otherwise.
    func testResolveComparesShapes() {
        XCTAssertEqual(PoseBufferOrientation.resolve(bufferSize: landscape, uprightSize: landscape), .up)
        XCTAssertEqual(PoseBufferOrientation.resolve(bufferSize: portrait, uprightSize: portrait), .up)
        XCTAssertEqual(PoseBufferOrientation.resolve(bufferSize: landscape, uprightSize: portrait), .right)
        XCTAssertEqual(PoseBufferOrientation.resolve(bufferSize: portrait, uprightSize: landscape), .right)
        XCTAssertEqual(PoseBufferOrientation.resolve(bufferSize: landscape, uprightSize: portrait, whenRotated: .left), .left)
        // The buffer may be a scaled-down copy of the frame.
        XCTAssertEqual(PoseBufferOrientation.resolve(bufferSize: PixelSize(width: 640, height: 360), uprightSize: landscape), .up)
        XCTAssertEqual(PoseBufferOrientation.resolve(bufferSize: PixelSize(width: 640, height: 360), uprightSize: portrait), .right)
        // Square pictures cannot be on their side.
        let square = PixelSize(width: 1080, height: 1080)
        XCTAssertEqual(PoseBufferOrientation.resolve(bufferSize: square, uprightSize: square), .up)
        XCTAssertEqual(PoseBufferOrientation.resolve(bufferSize: square, uprightSize: portrait), .up)
        // A setting that is not a quarter turn cannot explain a buffer on its side; the default is used.
        XCTAssertEqual(PoseBufferOrientation.resolve(bufferSize: landscape, uprightSize: portrait, whenRotated: .up), .right)
        XCTAssertEqual(PoseBufferOrientation.resolve(bufferSize: landscape, uprightSize: portrait, whenRotated: .down), .right)
    }

    /// Whatever is resolved, the buffer's upright shape then matches the frame's.
    func testResolvedOrientationMakesTheShapesAgree() {
        for buffer in [landscape, portrait] {
            for frame in [landscape, portrait] {
                let orientation = PoseBufferOrientation.resolve(bufferSize: buffer, uprightSize: frame)
                XCTAssertEqual(orientation.uprightSize(ofBuffer: buffer), frame)
            }
        }
    }
}
