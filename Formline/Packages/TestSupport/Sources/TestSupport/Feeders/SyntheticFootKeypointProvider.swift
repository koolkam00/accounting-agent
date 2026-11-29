import Core
import Foundation

/// Stands in for the FootPose model: serves the heel and toe keypoints carried by a synthetic frame, so the
/// FootPose path can be exercised without a model file. Switch `isAvailable` off to exercise the fallback.
public struct SyntheticFootKeypointProvider: FootKeypointProvider {
    /// Identifier reported while available, unless another one is passed to `init`.
    public static let defaultModelIdentifier = "synthetic-footpose"

    /// `false` behaves like a missing model file: no identifier, no keypoints.
    public var isAvailable: Bool
    private let identifier: String

    /// An available provider by default.
    public init(isAvailable: Bool = true, modelIdentifier: String = SyntheticFootKeypointProvider.defaultModelIdentifier) {
        self.isAvailable = isAvailable
        identifier = modelIdentifier
    }

    /// `nil` while unavailable, as for a missing model file.
    public var modelIdentifier: String? { isAvailable ? identifier : nil }

    /// Foot joints of the synthetic runner in this frame. Empty when the provider is unavailable, the frame is
    /// an image, the clip carries no foot keypoints, or `body` is not the runner (a bystander has no synthetic feet).
    public func footKeypoints(in frame: VideoFrame, body: PoseFrame) async throws -> [JointName: Keypoint] {
        guard isAvailable, case .syntheticPose(let carried) = frame.payload, Self.isSamePerson(body, carried) else { return [:] }
        return carried.joints.filter { $0.key.isFootModelJoint }
    }

    /// The body is the carried runner when their shared ankles (or, failing that, hips) are close together
    /// relative to the runner's own leg size. Detector noise is far below this threshold.
    static func isSamePerson(_ body: PoseFrame, _ carried: PoseFrame) -> Bool {
        let anchors: [JointName] = [.leftAnkle, .rightAnkle, .leftHip, .rightHip, .root]
        var scale = 0.0
        for side in BodySide.allCases {
            if let hip = carried.position(.hip(side)), let ankle = carried.position(.ankle(side)) {
                scale = max(scale, hip.distance(to: ankle))
            }
        }
        let tolerance = scale > 0 ? 0.25 * scale : 40
        var compared = 0
        for joint in anchors {
            guard let a = body.position(joint), let b = carried.position(joint) else { continue }
            compared += 1
            if a.distance(to: b) > tolerance { return false }
        }
        return compared > 0
    }
}
