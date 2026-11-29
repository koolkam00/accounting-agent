import Core
import Foundation

/// Measurements of how well a pose can be seen. Capture gates ("is the runner big enough in frame?") and analysis
/// refusals (`runnerTooSmall`, `poorKeypointConfidence`) are decided elsewhere from these numbers.
///
/// Every function answers `nil` rather than a guess when the pose cannot support the measurement.
/// Only Vision's 19 body joints are measured unless a joint list is passed, so a number never changes just because
/// the FootPose model was or was not available.
public enum PoseQuality {
    /// Joints below this confidence are treated as not seen (the spec's critical-frame threshold, §4.6.4).
    public static let defaultMinimumConfidence = 0.3

    /// Joints that mark the top of the body for `runnerHeightPixels`.
    public static let headJoints: [JointName] = [.nose, .leftEye, .rightEye, .leftEar, .rightEar, .neck]
    /// Joints that mark the bottom of the body for `runnerHeightPixels`.
    public static let ankleJoints: [JointName] = [.leftAnkle, .rightAnkle]

    // MARK: One frame

    /// Number of `joints` seen with at least `minimumConfidence` at a finite position.
    public static func confidentJointCount(in frame: PoseFrame, joints: [JointName] = JointName.visionJoints,
                                           minimumConfidence: Double = defaultMinimumConfidence) -> Int {
        confidentPositions(in: frame, joints: joints, minimumConfidence: minimumConfidence).count
    }

    /// Box around the confident joints, in image pixels. `nil` when none qualifies.
    public static func boundingBox(of frame: PoseFrame, joints: [JointName] = JointName.visionJoints,
                                   minimumConfidence: Double = defaultMinimumConfidence) -> PoseBounds? {
        PoseBounds(enclosing: confidentPositions(in: frame, joints: joints, minimumConfidence: minimumConfidence))
    }

    /// Runner height in pixels: the extent ALONG GRAVITY between the highest and the lowest confident body joint.
    ///
    /// This is the span of the detected joints (about eye level to the ankles), so it reads roughly 6–10 % short of
    /// full stature: the top of the head and the soles are not keypoints. It also shrinks a little in mid-stride.
    /// `nil` unless at least one head or neck joint AND at least one ankle are confident — with the head or the
    /// feet out of the picture the span is not a height.
    /// - Parameter gravityDown: `CaptureMetadata.gravityDown`; a zero or non-finite vector falls back to image-down.
    public static func runnerHeightPixels(in frame: PoseFrame, gravityDown: Vector2 = .imageDown,
                                          minimumConfidence: Double = defaultMinimumConfidence) -> Double? {
        guard confidentJointCount(in: frame, joints: headJoints, minimumConfidence: minimumConfidence) > 0,
              confidentJointCount(in: frame, joints: ankleJoints, minimumConfidence: minimumConfidence) > 0 else { return nil }
        let down = usableUnitVector(gravityDown)
        let heights = confidentPositions(in: frame, joints: JointName.visionJoints, minimumConfidence: minimumConfidence).map { $0.dot(down) }
        guard let lowest = heights.max(), let highest = heights.min() else { return nil }
        return lowest - highest
    }

    /// `runnerHeightPixels` as a share of the frame's own extent along gravity (the frame height for a level phone).
    /// `nil` when the height cannot be measured or the image size is not positive.
    public static func shareOfFrameHeight(in frame: PoseFrame, imageSize: PixelSize, gravityDown: Vector2 = .imageDown,
                                          minimumConfidence: Double = defaultMinimumConfidence) -> Double? {
        guard let height = runnerHeightPixels(in: frame, gravityDown: gravityDown, minimumConfidence: minimumConfidence),
              let frameExtent = frameExtentAlongGravity(imageSize: imageSize, gravityDown: gravityDown) else { return nil }
        return height / frameExtent
    }

    /// Mean detector confidence of `joints` in one frame. A joint that is missing counts as 0.
    /// `nil` only when `joints` is empty.
    public static func meanConfidence(of joints: [JointName], in frame: PoseFrame) -> Double? {
        guard !joints.isEmpty else { return nil }
        let total = joints.reduce(0.0) { $0 + confidence(of: $1, in: frame) }
        return total / Double(joints.count)
    }

    // MARK: Several frames

    /// Mean of the per-frame mean confidence of `joints`. `nil` when there are no frames or no joints.
    public static func meanConfidence(of joints: [JointName], in frames: [PoseFrame]) -> Double? {
        Stats.mean(frames.compactMap { meanConfidence(of: joints, in: $0) })
    }

    /// Median `runnerHeightPixels` over the frames in which it can be measured.
    public static func medianRunnerHeightPixels(in frames: [PoseFrame], gravityDown: Vector2 = .imageDown,
                                                minimumConfidence: Double = defaultMinimumConfidence) -> Double? {
        Stats.median(frames.compactMap { runnerHeightPixels(in: $0, gravityDown: gravityDown, minimumConfidence: minimumConfidence) })
    }

    /// Median `shareOfFrameHeight` over a track.
    public static func medianShareOfFrameHeight(in track: PoseTrack, gravityDown: Vector2 = .imageDown,
                                                minimumConfidence: Double = defaultMinimumConfidence) -> Double? {
        guard let height = medianRunnerHeightPixels(in: track.frames, gravityDown: gravityDown, minimumConfidence: minimumConfidence),
              let frameExtent = frameExtentAlongGravity(imageSize: track.imageSize, gravityDown: gravityDown) else { return nil }
        return height / frameExtent
    }

    /// Leg length in pixels: the median of hip→knee + knee→ankle over every frame and body side where all three
    /// joints are confident. This is the length that scales the 1-€ filter (contract B6). `nil` when no leg is seen.
    public static func legLengthPixels(in frames: [PoseFrame], minimumConfidence: Double = defaultMinimumConfidence) -> Double? {
        var lengths: [Double] = []
        for frame in frames {
            for side in BodySide.allCases {
                let joints: [JointName] = [.hip(side), .knee(side), .ankle(side)]
                let positions = confidentPositions(in: frame, joints: joints, minimumConfidence: minimumConfidence)
                guard positions.count == 3 else { continue }
                lengths.append(positions[0].distance(to: positions[1]) + positions[1].distance(to: positions[2]))
            }
        }
        guard let median = Stats.median(lengths), median > 0 else { return nil }
        return median
    }

    // MARK: Internals

    /// Positions of the joints that are present, finite and confident, in the order of `joints`.
    static func confidentPositions(in frame: PoseFrame, joints: [JointName], minimumConfidence: Double) -> [Vector2] {
        joints.compactMap { joint in
            guard let keypoint = frame.joints[joint], keypoint.confidence >= minimumConfidence,
                  keypoint.x.isFinite, keypoint.y.isFinite else { return nil }
            return keypoint.position
        }
    }

    private static func confidence(of joint: JointName, in frame: PoseFrame) -> Double {
        let value = frame.confidence(joint)
        return value.isFinite ? min(1, max(0, value)) : 0
    }

    private static func usableUnitVector(_ gravityDown: Vector2) -> Vector2 {
        guard gravityDown.x.isFinite, gravityDown.y.isFinite, gravityDown.length > 0 else { return .imageDown }
        return gravityDown.normalized
    }

    /// Length of the image rectangle's shadow on the gravity axis: the frame height when the phone is level.
    private static func frameExtentAlongGravity(imageSize: PixelSize, gravityDown: Vector2) -> Double? {
        guard imageSize.width.isFinite, imageSize.height.isFinite, imageSize.width > 0, imageSize.height > 0 else { return nil }
        let down = usableUnitVector(gravityDown)
        let extent = abs(down.x) * imageSize.width + abs(down.y) * imageSize.height
        return extent > 0 ? extent : nil
    }
}
