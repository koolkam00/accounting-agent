import Core
import Foundation

/// Builds the `CaptureFingerprint` that decides whether two sessions are comparable.
public struct CaptureFingerprintBuilder: Sendable, Equatable {
    /// Distance buckets are this wide, metres.
    public static let distanceBucketWidthMeters = 0.5

    public var thresholds: LiveCheckThresholds

    public init(thresholds: LiveCheckThresholds = LiveCheckThresholds()) {
        self.thresholds = thresholds
    }

    /// What is known about a capture. Anything `nil` is left out of the fingerprint rather than guessed.
    public struct Input: Sendable, Equatable {
        public var view: CameraView
        public var environment: CaptureEnvironment
        public var nominalFPS: Double
        public var isImported: Bool
        /// A pose of the runner standing or running in the picture; used for the near side, distance and lens height.
        public var referencePose: PoseFrame?
        public var frameSize: PixelSize
        public var motion: MotionSample?
        public var fieldOfViewDegrees: Double?
        public var runnerHeightCm: Double?
        /// Hardware model such as "iPhone17,1". Not an identifier of the person or the device.
        public var deviceModel: String?

        public init(view: CameraView, environment: CaptureEnvironment, nominalFPS: Double, isImported: Bool = false,
                    referencePose: PoseFrame? = nil, frameSize: PixelSize, motion: MotionSample? = nil,
                    fieldOfViewDegrees: Double? = nil, runnerHeightCm: Double? = nil, deviceModel: String? = nil) {
            self.view = view
            self.environment = environment
            self.nominalFPS = nominalFPS
            self.isImported = isImported
            self.referencePose = referencePose
            self.frameSize = frameSize
            self.motion = motion
            self.fieldOfViewDegrees = fieldOfViewDegrees
            self.runnerHeightCm = runnerHeightCm
            self.deviceModel = deviceModel
        }
    }

    public func fingerprint(for input: Input) -> CaptureFingerprint {
        let pose = input.referencePose
        let gravity = input.motion?.gravityDown ?? .imageDown
        let framing = pose.map {
            RunnerFraming.measure(pose: $0, frameSize: input.frameSize, gravityDown: gravity, minimumConfidence: thresholds.minimumJointConfidence)
        }
        let distance = LensHeightEstimator.distanceMeters(bodyHeightPixels: framing?.bodyHeightPixels, runnerHeightCm: input.runnerHeightCm,
                                                          frameSize: input.frameSize, fieldOfViewDegrees: input.fieldOfViewDegrees)
        let lensOffset = pose.flatMap {
            LensHeightEstimator.offsetShareOfBodyHeight(pose: $0, frameSize: input.frameSize, motion: input.motion,
                                                        fieldOfViewDegrees: input.fieldOfViewDegrees,
                                                        minimumConfidence: thresholds.minimumJointConfidence,
                                                        maxUncorrectedTiltDegrees: thresholds.lensHeightMaxUncorrectedTiltDegrees)
        }
        return CaptureFingerprint(
            view: input.view, environment: input.environment, fpsTier: FPSTier(fps: input.nominalFPS),
            nearSide: input.view == .side ? pose.flatMap { Self.nearSide(of: $0, gravityDown: gravity, minimumConfidence: thresholds.minimumJointConfidence) } : nil,
            isImported: input.isImported,
            distanceBucketMeters: distance.map(Self.distanceBucket),
            lensHeightBucket: lensOffset.map(lensHeightBucket),
            deviceModel: input.deviceModel)
    }

    /// Rounds a distance to the nearest half metre.
    public static func distanceBucket(forMeters meters: Double) -> Double {
        (meters / distanceBucketWidthMeters).rounded() * distanceBucketWidthMeters
    }

    /// 0 = at hip height, +1 = noticeably high, −1 = noticeably low (the same limit as the live check's pass band).
    public func lensHeightBucket(forOffsetShare offset: Double) -> Int {
        if abs(offset) <= thresholds.lensHeightPassShare { return 0 }
        return offset > 0 ? 1 : -1
    }

    /// The body side facing the camera in a side view.
    ///
    /// A runner facing image-right shows their right side (the same rule as `RunPass`). Facing is read from the
    /// nose relative to the shoulders (or the neck); when the head cannot settle it, the side whose hip, knee
    /// and ankle are seen with more confidence is taken as near (spec §4.6.5). `nil` when neither can tell.
    public static func nearSide(of pose: PoseFrame, gravityDown: Vector2, minimumConfidence: Double = 0.3) -> BodySide? {
        let down = gravityDown.length > 0 ? gravityDown.normalized : Vector2.imageDown
        var horizontal = Vector2(x: down.y, y: -down.x)
        if horizontal.x < 0 { horizontal = horizontal * -1 }      // pointing towards image-right
        func confident(_ joint: JointName) -> Vector2? {
            guard let keypoint = pose.joints[joint], keypoint.confidence >= minimumConfidence else { return nil }
            return keypoint.position
        }
        let shoulders = [confident(.leftShoulder), confident(.rightShoulder)].compactMap { $0 }
        let trunkTop = shoulders.isEmpty ? confident(.neck) : shoulders.reduce(Vector2.zero, +) / Double(shoulders.count)
        if let nose = confident(.nose), let trunkTop {
            let lead = (nose - trunkTop).dot(horizontal)
            if abs(lead) > 0 { return lead > 0 ? .right : .left }
        }
        func legConfidence(_ side: BodySide) -> Double {
            (pose.confidence(.hip(side)) + pose.confidence(.knee(side)) + pose.confidence(.ankle(side))) / 3
        }
        let left = legConfidence(.left)
        let right = legConfidence(.right)
        if left == right { return nil }
        return left > right ? .left : .right
    }
}
