import Core
import Foundation

/// Turns about a second of the runner standing still into a `StandingCalibration`.
///
/// Feed it live poses with `add`. It keeps the most recent run of frames in which the runner has not moved:
/// the nose, the hips and the ankles together stay within `stillnessShareOfBodyHeight` of where they were at the
/// start of the run (and no single one of them strays more than three times that). Once that run covers `stableDurationSeconds` the calibration is measured on the per-joint
/// MEDIAN position over the run, which removes most keypoint jitter.
///
/// Measured, by the definitions in `Core.StandingCalibration`:
/// - `ankleToNosePixels`: distance from the nose to the midpoint of the two ankles (one ankle if only one is seen);
/// - `legLengthPixels`: hip→knee + knee→ankle of the leg facing the camera (the one with the higher mean
///   keypoint confidence, spec §4.6.5);
/// - standing foot angles (heel→big toe against the ground line, positive = toe higher than heel), only when
///   FootPose keypoints are present;
/// - `standingPelvisAngleDegrees` belongs to the rear view [v1.1] and is left `nil`.
public struct StandingCalibrator: Sendable, Equatable {
    public struct Configuration: Sendable, Equatable {
        /// How long the runner must stand still ("pose stable for ~1 s").
        public var stableDurationSeconds: TimeInterval = 1.0
        /// How far the anchor joints may shift together during that time, as a share of body height (2 % ≈ 3.5 cm).
        public var stillnessShareOfBodyHeight = 0.02
        /// Fewest frames a calibration may rest on, however fast they arrive.
        public var minimumFrameCount = 5
        /// Keypoints below this confidence are not used.
        public var minimumJointConfidence = 0.3
        /// Longest stretch without a measurable pose (no head, or no ankle) that does not restart the run.
        public var maximumGapSeconds: TimeInterval = 0.25

        public init() {}
    }

    /// What `add` reports after each frame.
    public enum Progress: Sendable, Equatable {
        /// Still collecting; the value is the share of the stable duration covered so far (0…1).
        case collecting(Double)
        /// The run of still frames is long enough.
        case complete(StandingCalibration)
    }

    public let configuration: Configuration
    private var window: [PoseFrame] = []
    private var gravity = Vector2.imageDown

    static let anchorJoints: [JointName] = [.nose, .leftHip, .rightHip, .root, .leftAnkle, .rightAnkle]
    /// One anchor joint may stray this many times further than the joints may shift together.
    static let singleJointToleranceFactor = 3.0

    public init(configuration: Configuration = Configuration()) {
        self.configuration = configuration
    }

    /// The still frames collected so far (for the perpendicularity estimate taken at the same moment).
    public var stableFrames: [PoseFrame] { window }

    /// Adds one live pose. Movement restarts the run from this frame.
    public mutating func add(_ pose: PoseFrame, gravityDown: Vector2) -> Progress {
        if gravityDown.length > 0 { gravity = gravityDown.normalized }
        guard isUsable(pose) else {
            // One frame without a head or without ankles is a detector hiccup, not movement: skip it. A longer
            // gap means the runner is no longer standing there.
            if let last = window.last, pose.timestamp - last.timestamp <= configuration.maximumGapSeconds, pose.timestamp > last.timestamp {
                return .collecting(min(0.99, progressFraction))
            }
            window.removeAll()
            return .collecting(0)
        }
        if let first = window.first, let last = window.last, pose.timestamp <= last.timestamp || hasMoved(pose, since: first) {
            window.removeAll()
        }
        window.append(pose)
        // A hair of slack: 240 frames at 240 fps cover 1 s up to rounding.
        guard Self.coveredDuration(of: window) >= configuration.stableDurationSeconds - 1e-9, window.count >= configuration.minimumFrameCount,
              let calibration = Self.calibration(from: window, gravityDown: gravity, minimumConfidence: configuration.minimumJointConfidence)
        else { return .collecting(min(0.99, progressFraction)) }
        return .complete(calibration)
    }

    /// Share of the stable duration the current run of still frames covers, 0…1.
    private var progressFraction: Double {
        guard configuration.stableDurationSeconds > 0 else { return 1 }
        return min(1, Self.coveredDuration(of: window) / configuration.stableDurationSeconds)
    }

    /// Forgets the frames collected so far.
    public mutating func reset() {
        window.removeAll()
    }

    /// Footage covered by a run of frames: each frame stands for one frame interval, so `n` frames at a steady
    /// rate cover `n` intervals (60 frames at 60 fps = 1 s), not `n − 1`.
    static func coveredDuration(of frames: [PoseFrame]) -> TimeInterval {
        guard let first = frames.first, let last = frames.last, frames.count >= 2 else { return 0 }
        let span = last.timestamp - first.timestamp
        return span * Double(frames.count) / Double(frames.count - 1)
    }

    /// Measures a calibration on the per-joint median of `frames`. `nil` when the nose or both ankles are missing.
    public static func calibration(from frames: [PoseFrame], gravityDown: Vector2, minimumConfidence: Double = 0.3) -> StandingCalibration? {
        guard !frames.isEmpty else { return nil }
        let pose = medianPose(of: frames, minimumConfidence: minimumConfidence)
        guard let nose = pose.position(.nose) else { return nil }
        let ankles = [pose.position(.leftAnkle), pose.position(.rightAnkle)].compactMap { $0 }
        guard !ankles.isEmpty else { return nil }
        let ankleMid = ankles.reduce(Vector2.zero, +) / Double(ankles.count)
        let ankleToNose = nose.distance(to: ankleMid)
        guard ankleToNose > 0 else { return nil }

        func legLength(_ side: BodySide) -> Double? {
            guard let hip = pose.position(.hip(side)), let knee = pose.position(.knee(side)), let ankle = pose.position(.ankle(side)) else { return nil }
            return hip.distance(to: knee) + knee.distance(to: ankle)
        }
        func legConfidence(_ side: BodySide) -> Double {
            (pose.confidence(.hip(side)) + pose.confidence(.knee(side)) + pose.confidence(.ankle(side))) / 3
        }
        let nearSide: BodySide = legConfidence(.left) > legConfidence(.right) ? .left : .right
        let down = gravityDown.length > 0 ? gravityDown.normalized : Vector2.imageDown
        let horizontal = Vector2(x: down.y, y: -down.x)
        func footAngle(_ side: BodySide) -> Double? {
            guard let heel = pose.position(.heel(side)), let toe = pose.position(.bigToe(side)) else { return nil }
            let sole = toe - heel
            let run = abs(sole.dot(horizontal))
            guard run > 0 else { return nil }
            // Rise is against gravity; the run is taken along whichever way the foot points.
            return Angles.degrees(fromRadians: atan2(-sole.dot(down), run))
        }
        return StandingCalibration(ankleToNosePixels: ankleToNose, legLengthPixels: legLength(nearSide) ?? legLength(nearSide.opposite),
                                   standingFootAngleLeftDegrees: footAngle(.left), standingFootAngleRightDegrees: footAngle(.right))
    }

    /// Per-joint median position and median confidence over the frames in which the joint is confidently seen.
    static func medianPose(of frames: [PoseFrame], minimumConfidence: Double) -> PoseFrame {
        var joints: [JointName: Keypoint] = [:]
        for joint in JointName.allCases {
            let seen = frames.compactMap { $0.joints[joint] }.filter { $0.confidence >= minimumConfidence && $0.x.isFinite && $0.y.isFinite }
            guard let x = Stats.median(seen.map(\.x)), let y = Stats.median(seen.map(\.y)),
                  let confidence = Stats.median(seen.map(\.confidence)) else { continue }
            joints[joint] = Keypoint(x: x, y: y, confidence: confidence)
        }
        let last = frames.last
        return PoseFrame(index: last?.index ?? 0, timestamp: last?.timestamp ?? 0, joints: joints)
    }

    // MARK: - Stillness

    private func isUsable(_ pose: PoseFrame) -> Bool {
        bodyHeight(of: pose) != nil
    }

    private func bodyHeight(of pose: PoseFrame) -> Double? {
        RunnerFraming.measure(pose: pose, frameSize: PixelSize(width: 1, height: 1), gravityDown: gravity,
                              minimumConfidence: configuration.minimumJointConfidence).bodyHeightPixels
    }

    /// Moved = the anchor joints have shifted together by more than the tolerance, or any one of them by more
    /// than three times that. Averaging over the joints seen in both frames keeps keypoint jitter (which is
    /// independent from joint to joint) from reading as movement.
    private func hasMoved(_ pose: PoseFrame, since reference: PoseFrame) -> Bool {
        guard let height = bodyHeight(of: reference) else { return true }
        let tolerance = configuration.stillnessShareOfBodyHeight * height
        var sum = Vector2.zero
        var count = 0
        for joint in Self.anchorJoints {
            guard let now = pose.joints[joint], let then = reference.joints[joint],
                  now.confidence >= configuration.minimumJointConfidence, then.confidence >= configuration.minimumJointConfidence else { continue }
            let shift = now.position - then.position
            if shift.length > Self.singleJointToleranceFactor * tolerance { return true }
            sum = sum + shift
            count += 1
        }
        guard count > 0 else { return true }
        return (sum / Double(count)).length > tolerance
    }
}
