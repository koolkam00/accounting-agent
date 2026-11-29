#if os(iOS)
import Core
import CoreVideo
import Foundation
import ImageIO
import Vision

/// Finds body keypoints with Apple's Vision framework (`VNDetectHumanBodyPoseRequest`).
///
/// **Vision runs on this device.** The request is performed in-process on the frame's pixel buffer; this type opens
/// no network connection, uploads nothing and writes nothing to disk.
///
/// It is a thin adapter: the frame's pixel buffer goes in, every detected person comes out. Which of them is the
/// runner is `RunnerTracker`'s business, and all coordinate rules live in `VisionGeometry` and
/// `PoseBufferOrientation`, which are unit-tested without Vision.
///
/// - Vision's 19 joints map one-to-one onto `JointName.visionJoints`. Vision names left and right from the
///   SUBJECT's point of view (WWDC20 session 10653: "this is the subject's right arm, not the one on the right
///   side of the image"), which is also Core's convention.
/// - Vision reports normalised points with the origin at the bottom-left of the upright picture; they are
///   converted to upright top-left pixels of `frame.size`.
/// - A frame without an image payload (a synthetic frame) yields nobody.
public struct VisionPoseProvider: PoseProvider {
    /// Recorded in `AnalysisVersion.poseModel`.
    public static let bodyModelIdentifier = "vision-body-2d"

    public var modelIdentifier: String { Self.bodyModelIdentifier }
    /// Orientation assumed for a buffer whose shape is the frame's upright shape turned on its side.
    public let rotatedBufferOrientation: PoseBufferOrientation
    /// Joints Vision is less sure of than this are left out.
    public let minimumJointConfidence: Double

    public init(rotatedBufferOrientation: PoseBufferOrientation = .right,
                minimumJointConfidence: Double = VisionGeometry.defaultMinimumJointConfidence) {
        self.rotatedBufferOrientation = rotatedBufferOrientation
        self.minimumJointConfidence = minimumJointConfidence
    }

    public func poses(in frame: VideoFrame) async throws -> [PoseFrame] {
        guard case .image(let image) = frame.payload, let buffer = image.pixelBuffer else { return [] }
        let bufferSize = PixelSize(width: Double(CVPixelBufferGetWidth(buffer)), height: Double(CVPixelBufferGetHeight(buffer)))
        let orientation = PoseBufferOrientation.resolve(bufferSize: bufferSize, uprightSize: frame.size,
                                                        whenRotated: rotatedBufferOrientation)

        let request = VNDetectHumanBodyPoseRequest()
        let handler = VNImageRequestHandler(cvPixelBuffer: buffer, orientation: orientation.imagePropertyOrientation, options: [:])
        try handler.perform([request])

        var people: [PoseFrame] = []
        for observation in request.results ?? [] {
            let points = try observation.recognizedPoints(.all)
            var joints: [JointName: Keypoint] = [:]
            for joint in JointName.visionJoints {
                guard let name = Self.visionJointName(for: joint), let point = points[name] else { continue }
                joints[joint] = VisionGeometry.keypoint(normalizedX: point.x, normalizedY: point.y,
                                                        confidence: Double(point.confidence), uprightSize: frame.size,
                                                        minimumConfidence: minimumJointConfidence)
            }
            if !joints.isEmpty {
                people.append(PoseFrame(index: frame.index, timestamp: frame.timestamp, joints: joints))
            }
        }
        return people
    }

    private typealias VisionJoint = VNHumanBodyPoseObservation.JointName

    /// Vision's name for a Core joint; `nil` for the heel and toe joints, which Vision does not have.
    private static func visionJointName(for joint: JointName) -> VNHumanBodyPoseObservation.JointName? {
        switch joint {
        case .nose: return VisionJoint.nose
        case .leftEye: return VisionJoint.leftEye
        case .rightEye: return VisionJoint.rightEye
        case .leftEar: return VisionJoint.leftEar
        case .rightEar: return VisionJoint.rightEar
        case .neck: return VisionJoint.neck
        case .leftShoulder: return VisionJoint.leftShoulder
        case .rightShoulder: return VisionJoint.rightShoulder
        case .leftElbow: return VisionJoint.leftElbow
        case .rightElbow: return VisionJoint.rightElbow
        case .leftWrist: return VisionJoint.leftWrist
        case .rightWrist: return VisionJoint.rightWrist
        case .root: return VisionJoint.root
        case .leftHip: return VisionJoint.leftHip
        case .rightHip: return VisionJoint.rightHip
        case .leftKnee: return VisionJoint.leftKnee
        case .rightKnee: return VisionJoint.rightKnee
        case .leftAnkle: return VisionJoint.leftAnkle
        case .rightAnkle: return VisionJoint.rightAnkle
        case .leftHeel, .rightHeel, .leftBigToe, .rightBigToe, .leftSmallToe, .rightSmallToe: return nil
        }
    }
}

extension PoseBufferOrientation {
    /// The ImageIO orientation of the same name, as Vision's request handlers take it.
    var imagePropertyOrientation: CGImagePropertyOrientation {
        switch self {
        case .up: return .up
        case .right: return .right
        case .down: return .down
        case .left: return .left
        }
    }
}
#endif
