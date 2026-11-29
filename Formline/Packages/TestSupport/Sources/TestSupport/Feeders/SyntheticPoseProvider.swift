import Core
import Foundation

/// A second person in the picture, for testing that PoseKit picks and follows the runner.
public struct SyntheticBystander: Sendable, Equatable {
    /// Keypoints in image pixels. The same pose is reported in every frame.
    public var joints: [JointName: Keypoint]
    /// Report the bystander BEFORE the runner (providers make no promise about order).
    public var listedFirst: Bool

    /// A bystander with hand-made keypoints.
    public init(joints: [JointName: Keypoint], listedFirst: Bool = false) {
        self.joints = joints
        self.listedFirst = listedFirst
    }

    /// A person standing upright and still, feet at `feet` (image pixels), `heightPixels` tall, facing image-right.
    public static func standing(feet: Vector2, heightPixels: Double, confidence: Double = 0.7, listedFirst: Bool = false) -> SyntheticBystander {
        let height = 1.75
        let dimensions = BodyDimensions(height: height, legLengthOverride: nil)
        let pose = StandingFigure.pose(dimensions: dimensions, foot: dimensions.foot(heelKeypointLift: 0))
        let scale = heightPixels / height
        var joints: [JointName: Keypoint] = [:]
        for joint in pose.joints(dimensions: dimensions, includeFoot: false) {
            joints[joint.name] = Keypoint(x: feet.x + joint.position.x * scale, y: feet.y - joint.position.y * scale, confidence: confidence)
        }
        return SyntheticBystander(joints: joints, listedFirst: listedFirst)
    }
}

/// The simulator's pose detector: returns the pose carried by a synthetic frame (contract B4).
///
/// - A frame with a `.syntheticPose` payload yields that person (an empty pose means nobody is in the picture),
///   plus the bystander when one is configured.
/// - A frame with an `.image` payload yields nobody: there is nothing to read a pose from.
///
/// Like Vision, it reports only the 19 body joints unless `includesFootJoints` is set; the six FootPose joints
/// are served separately by `SyntheticFootKeypointProvider`.
public struct SyntheticPoseProvider: PoseProvider {
    /// Identifier recorded in `AnalysisVersion.poseModel` unless another one is passed to `init`.
    public static let defaultModelIdentifier = "synthetic-body-2d"

    /// `PoseProvider`: identifier recorded in `AnalysisVersion.poseModel`.
    public var modelIdentifier: String
    /// Pass the heel/toe joints through with the body joints (default `false`).
    public var includesFootJoints: Bool
    /// Frame indices at which the detector finds nobody, whatever the frame carries.
    public var noPersonFrameIndices: Set<Int>
    /// A second person reported in every synthetic frame; `nil` for none.
    public var bystander: SyntheticBystander?

    /// A detector that reports the carried runner, 19 body joints, nobody else.
    public init(modelIdentifier: String = SyntheticPoseProvider.defaultModelIdentifier, includesFootJoints: Bool = false,
                noPersonFrameIndices: Set<Int> = [], bystander: SyntheticBystander? = nil) {
        self.modelIdentifier = modelIdentifier
        self.includesFootJoints = includesFootJoints
        self.noPersonFrameIndices = noPersonFrameIndices
        self.bystander = bystander
    }

    /// `PoseProvider`: the carried runner (unless the frame is empty or listed in `noPersonFrameIndices`) and
    /// the bystander, each stamped with the frame's index and timestamp. Empty for an image frame.
    public func poses(in frame: VideoFrame) async throws -> [PoseFrame] {
        guard case .syntheticPose(let carried) = frame.payload else { return [] }
        var people: [PoseFrame] = []
        if !noPersonFrameIndices.contains(frame.index) {
            let joints = includesFootJoints ? carried.joints : carried.joints.filter { !$0.key.isFootModelJoint }
            if !joints.isEmpty {
                people.append(PoseFrame(index: frame.index, timestamp: frame.timestamp, joints: joints))
            }
        }
        if let bystander {
            let person = PoseFrame(index: frame.index, timestamp: frame.timestamp, joints: bystander.joints)
            if bystander.listedFirst { people.insert(person, at: 0) } else { people.append(person) }
        }
        return people
    }
}
