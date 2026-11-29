import Foundation

/// 2D vector. Image space uses pixels with the origin at the top-left, +x right, +y DOWN,
/// in the upright (displayed) orientation of the clip.
public struct Vector2: Codable, Sendable, Equatable, Hashable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    public static let zero = Vector2(x: 0, y: 0)
    /// Image-space "down" when the phone is perfectly level.
    public static let imageDown = Vector2(x: 0, y: 1)

    public var length: Double { (x * x + y * y).squareRoot() }

    public var normalized: Vector2 {
        let l = length
        return l > 0 ? Vector2(x: x / l, y: y / l) : .zero
    }

    public func dot(_ other: Vector2) -> Double { x * other.x + y * other.y }
    /// z-component of the 3D cross product.
    public func cross(_ other: Vector2) -> Double { x * other.y - y * other.x }
    public func distance(to other: Vector2) -> Double { (self - other).length }

    public static func + (l: Vector2, r: Vector2) -> Vector2 { Vector2(x: l.x + r.x, y: l.y + r.y) }
    public static func - (l: Vector2, r: Vector2) -> Vector2 { Vector2(x: l.x - r.x, y: l.y - r.y) }
    public static func * (l: Vector2, r: Double) -> Vector2 { Vector2(x: l.x * r, y: l.y * r) }
    public static func / (l: Vector2, r: Double) -> Vector2 { Vector2(x: l.x / r, y: l.y / r) }
}

public struct PixelSize: Codable, Sendable, Equatable, Hashable {
    public var width: Double
    public var height: Double

    public init(width: Double, height: Double) {
        self.width = width
        self.height = height
    }
}

/// The 19 joints of Vision's `VNDetectHumanBodyPoseRequest` plus the 6 FootPose keypoints.
public enum JointName: String, Codable, Sendable, CaseIterable, Hashable, CodingKeyRepresentable {
    case nose, leftEye, rightEye, leftEar, rightEar
    case neck
    case leftShoulder, rightShoulder
    case leftElbow, rightElbow
    case leftWrist, rightWrist
    case root
    case leftHip, rightHip
    case leftKnee, rightKnee
    case leftAnkle, rightAnkle
    // FootPose (custom Core ML model). Vision has no heel/toe points.
    case leftHeel, rightHeel
    case leftBigToe, rightBigToe
    case leftSmallToe, rightSmallToe

    public static let visionJoints: [JointName] = [
        .nose, .leftEye, .rightEye, .leftEar, .rightEar, .neck,
        .leftShoulder, .rightShoulder, .leftElbow, .rightElbow, .leftWrist, .rightWrist,
        .root, .leftHip, .rightHip, .leftKnee, .rightKnee, .leftAnkle, .rightAnkle,
    ]

    public static let footJoints: [JointName] = [
        .leftHeel, .rightHeel, .leftBigToe, .rightBigToe, .leftSmallToe, .rightSmallToe,
    ]

    public var isFootModelJoint: Bool { JointName.footJoints.contains(self) }

    public var side: BodySide? {
        if rawValue.hasPrefix("left") { return .left }
        if rawValue.hasPrefix("right") { return .right }
        return nil
    }

    public static func shoulder(_ side: BodySide) -> JointName { side == .left ? .leftShoulder : .rightShoulder }
    public static func elbow(_ side: BodySide) -> JointName { side == .left ? .leftElbow : .rightElbow }
    public static func wrist(_ side: BodySide) -> JointName { side == .left ? .leftWrist : .rightWrist }
    public static func hip(_ side: BodySide) -> JointName { side == .left ? .leftHip : .rightHip }
    public static func knee(_ side: BodySide) -> JointName { side == .left ? .leftKnee : .rightKnee }
    public static func ankle(_ side: BodySide) -> JointName { side == .left ? .leftAnkle : .rightAnkle }
    public static func heel(_ side: BodySide) -> JointName { side == .left ? .leftHeel : .rightHeel }
    public static func bigToe(_ side: BodySide) -> JointName { side == .left ? .leftBigToe : .rightBigToe }
    public static func smallToe(_ side: BodySide) -> JointName { side == .left ? .leftSmallToe : .rightSmallToe }
}

public struct Keypoint: Codable, Sendable, Equatable, Hashable {
    /// Pixels, image space (see `Vector2`).
    public var x: Double
    public var y: Double
    /// 0…1 detector confidence.
    public var confidence: Double

    public init(x: Double, y: Double, confidence: Double) {
        self.x = x
        self.y = y
        self.confidence = confidence
    }

    public var position: Vector2 { Vector2(x: x, y: y) }
}

/// One person's keypoints in one frame.
public struct PoseFrame: Codable, Sendable, Equatable {
    public var index: Int
    /// Seconds from the start of the clip.
    public var timestamp: TimeInterval
    public var joints: [JointName: Keypoint]

    public init(index: Int, timestamp: TimeInterval, joints: [JointName: Keypoint]) {
        self.index = index
        self.timestamp = timestamp
        self.joints = joints
    }

    public subscript(joint: JointName) -> Keypoint? {
        get { joints[joint] }
        set { joints[joint] = newValue }
    }

    public func position(_ joint: JointName) -> Vector2? { joints[joint]?.position }

    public func confidence(_ joint: JointName) -> Double { joints[joint]?.confidence ?? 0 }

    /// Midpoint of two joints; confidence is the lower of the two.
    public func midpoint(_ a: JointName, _ b: JointName) -> Keypoint? {
        guard let ka = joints[a], let kb = joints[b] else { return nil }
        return Keypoint(x: (ka.x + kb.x) / 2, y: (ka.y + kb.y) / 2, confidence: min(ka.confidence, kb.confidence))
    }

    public var hipMid: Keypoint? { midpoint(.leftHip, .rightHip) }
    public var shoulderMid: Keypoint? { midpoint(.leftShoulder, .rightShoulder) }
}

public enum PoseSource: String, Codable, Sendable, CaseIterable {
    case vision
    case synthetic
    case fixture
}

/// The tracked runner across a clip. Frames are in ascending timestamp order; frames with no detection are omitted.
public struct PoseTrack: Codable, Sendable, Equatable {
    public var frames: [PoseFrame]
    public var nominalFPS: Double
    public var imageSize: PixelSize
    /// True when heel/toe keypoints from FootPose are present.
    public var hasFootKeypoints: Bool
    public var source: PoseSource

    public init(frames: [PoseFrame], nominalFPS: Double, imageSize: PixelSize, hasFootKeypoints: Bool, source: PoseSource) {
        self.frames = frames
        self.nominalFPS = nominalFPS
        self.imageSize = imageSize
        self.hasFootKeypoints = hasFootKeypoints
        self.source = source
    }

    public var duration: TimeInterval {
        guard let first = frames.first, let last = frames.last else { return 0 }
        return last.timestamp - first.timestamp
    }

    public var fpsTier: FPSTier { FPSTier(fps: nominalFPS) }
}
