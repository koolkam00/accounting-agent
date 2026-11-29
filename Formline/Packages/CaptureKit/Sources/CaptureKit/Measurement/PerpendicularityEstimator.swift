import Core
import Foundation

/// How far the camera is from square-on, read off the runner's own body.
public struct PerpendicularityEstimate: Sendable, Equatable {
    /// Side view: degrees between the lens axis and the line perpendicular to the runner's path. 0 = perfect.
    /// Always ≥ 0: left and right cannot be told apart from one picture.
    public var yawDegrees: Double
    /// The perpendicularity term of `CaptureQuality`: 1 at 0°, falling linearly to 0 at
    /// `PerpendicularityEstimator.yawForZeroScoreDegrees`.
    public var score: Double
    /// Number of frames the estimate rests on.
    public var frameCount: Int

    public init(yawDegrees: Double, score: Double, frameCount: Int) {
        self.yawDegrees = yawDegrees
        self.score = score
        self.frameCount = frameCount
    }
}

/// Estimates camera yaw from the apparent separation of the two shoulders and the two hips.
///
/// **Side view.** Seen exactly side-on, the left and right shoulder (and the two hips) hide each other: their
/// horizontal separation in the picture is zero. Turn the camera by an angle ψ and the far joint slides sideways
/// by `width · sin ψ`. Dividing by the torso length (hipMid→shoulderMid), which the yaw does not shorten for an
/// upright trunk, cancels the image scale:
/// ```
/// sin ψ = (Δshoulders + Δhips) / torso · torsoShare / (shoulderShare + hipShare)
/// ```
/// with the three body shares from `CaptureAnthropometry`. "Horizontal" is perpendicular to gravity, so a rolled
/// phone does not read as yaw. Summing the two separations weights the wider (better resolved) pair more.
///
/// Limits, stated plainly: body proportions vary by several percent; a standing runner who is not facing along
/// their path reads as camera yaw (the two cannot be told apart, and either way the view is not side-on); and
/// during running the shoulders counter-rotate, which reads as extra yaw. So the estimate is taken while the
/// runner stands for calibration, and from the median over many frames for imported clips.
///
/// **Rear view** [v1.1, flag `rearView`]: not estimated yet; `estimate` returns `nil`.
public struct PerpendicularityEstimator: Sendable, Equatable {
    /// Yaw at which the quality score reaches 0, degrees (the same scale the synthetic clips use).
    public static let yawForZeroScoreDegrees = 30.0

    /// Keypoints below this confidence are not used.
    public var minimumJointConfidence: Double

    public init(minimumJointConfidence: Double = 0.3) {
        self.minimumJointConfidence = minimumJointConfidence
    }

    /// The quality score for a yaw: `max(0, 1 − |yaw| / 30°)`.
    public static func score(forYawDegrees yaw: Double) -> Double {
        guard yaw.isFinite else { return 0 }
        return max(0, 1 - abs(yaw) / yawForZeroScoreDegrees)
    }

    /// Yaw from one pose. `nil` when the view is not `.side`, when neither the shoulder pair nor the hip pair is
    /// confidently visible, or when the torso length cannot be measured.
    public func estimate(pose: PoseFrame, gravityDown: Vector2, view: CameraView = .side) -> PerpendicularityEstimate? {
        guard let yaw = yawDegrees(pose: pose, gravityDown: gravityDown, view: view) else { return nil }
        return PerpendicularityEstimate(yawDegrees: yaw, score: Self.score(forYawDegrees: yaw), frameCount: 1)
    }

    /// Median yaw over many frames (frames that cannot be judged are skipped). `nil` when none can.
    public func estimate(frames: [PoseFrame], gravityDown: Vector2, view: CameraView = .side) -> PerpendicularityEstimate? {
        let yaws = frames.compactMap { yawDegrees(pose: $0, gravityDown: gravityDown, view: view) }
        guard let median = Stats.median(yaws) else { return nil }
        return PerpendicularityEstimate(yawDegrees: median, score: Self.score(forYawDegrees: median), frameCount: yaws.count)
    }

    private func yawDegrees(pose: PoseFrame, gravityDown: Vector2, view: CameraView) -> Double? {
        guard view == .side, gravityDown.length > 0 else { return nil }
        let down = gravityDown.normalized
        let horizontal = Vector2(x: down.y, y: -down.x)
        func confident(_ joint: JointName) -> Vector2? {
            guard let keypoint = pose.joints[joint], keypoint.confidence >= minimumJointConfidence else { return nil }
            return keypoint.position
        }
        let shoulders = pair(confident(.leftShoulder), confident(.rightShoulder))
        let hips = pair(confident(.leftHip), confident(.rightHip))
        // The torso needs a point at each end: the pair's midpoint; with one of the pair hidden, the other one
        // (it is at most half a separation off to the side); failing that the neck / root joint.
        guard let top = shoulders.map(midpoint) ?? confident(.leftShoulder) ?? confident(.rightShoulder) ?? confident(.neck),
              let bottom = hips.map(midpoint) ?? confident(.leftHip) ?? confident(.rightHip) ?? confident(.root) else { return nil }
        let torso = top.distance(to: bottom)
        guard torso > 0 else { return nil }

        var separation = 0.0
        var expectedShare = 0.0
        if let shoulders {
            separation += abs((shoulders.0 - shoulders.1).dot(horizontal))
            expectedShare += CaptureAnthropometry.shoulderWidthShareOfHeight
        }
        if let hips {
            separation += abs((hips.0 - hips.1).dot(horizontal))
            expectedShare += CaptureAnthropometry.hipWidthShareOfHeight
        }
        guard expectedShare > 0 else { return nil }
        let sine = separation / torso * CaptureAnthropometry.torsoShareOfHeight / expectedShare
        guard sine.isFinite else { return nil }
        return Angles.degrees(fromRadians: asin(min(1, sine)))
    }

    private func pair(_ a: Vector2?, _ b: Vector2?) -> (Vector2, Vector2)? {
        guard let a, let b else { return nil }
        return (a, b)
    }

    private func midpoint(_ pair: (Vector2, Vector2)) -> Vector2 {
        (pair.0 + pair.1) / 2
    }
}
