import Core

/// The MVP's foot keypoint provider: there is no FootPose model, so it is never available and returns nothing.
/// With it, the [F] metrics take their ankle fallback (S2 and S8 capped at low confidence, S9 not reported).
public struct UnavailableFootKeypointProvider: FootKeypointProvider {
    public init() {}

    public var isAvailable: Bool { false }
    public var modelIdentifier: String? { nil }

    public func footKeypoints(in frame: VideoFrame, body: PoseFrame) async throws -> [JointName: Keypoint] {
        [:]
    }
}
