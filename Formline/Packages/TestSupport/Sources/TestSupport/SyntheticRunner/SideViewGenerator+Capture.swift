import Core
import Foundation

extension SideViewGenerator {
    /// Length of the standing calibration recording, seconds.
    static let standingDurationSeconds = 1.0
    /// Camera yaw (degrees) at which the perpendicularity term of capture quality reaches 0.
    static let yawForZeroPerpendicularity = 30.0
    /// Runner height as a share of frame height at which the runner-size term reaches 1.
    static let runnerShareForFullSize = 0.3

    /// The standing recording and the calibration a perfect detector would measure on it.
    func standingCalibration(model: SagittalRunnerModel, placement: PassPlacement, projection: SideCameraProjection,
                             detector: DetectorModel) -> (frames: [PoseFrame], calibration: StandingCalibration) {
        let foot = model.stance(.left).foot
        let pose = StandingFigure.pose(dimensions: model.dimensions, foot: foot)
        var clean: [JointName: Keypoint] = [:]
        for joint in pose.joints(dimensions: model.dimensions, includeFoot: config.includeFootKeypoints) {
            let pixel = placement.pixel(joint, at: 0, projection: projection)
            guard projection.contains(pixel) else { continue }
            clean[joint.name] = Keypoint(x: pixel.x, y: pixel.y, confidence: detector.confidence(of: joint, in: pose, nearSide: placement.nearSide))
        }

        // A separate random stream, so the clip's length never changes the standing noise.
        var generator = SeededGenerator(seed: config.seed ^ 0x5354_414E_4449_4E47)
        let count = max(1, Int((Self.standingDurationSeconds * config.fps).rounded()))
        var frames: [PoseFrame] = []
        frames.reserveCapacity(count)
        for index in 0..<count {
            var joints: [JointName: Keypoint] = [:]
            for name in JointName.allCases {
                guard let keypoint = clean[name] else { continue }
                let isFar = name.side.map { $0 != placement.nearSide } ?? false
                if let degraded = detector.degrade(keypoint, isFarSide: isFar, using: &generator) { joints[name] = degraded }
            }
            frames.append(PoseFrame(index: index, timestamp: Double(index) / config.fps, joints: joints))
        }
        return (frames, Self.calibration(from: PoseFrame(index: 0, timestamp: 0, joints: clean), nearSide: placement.nearSide,
                                         direction: placement.direction, gravityDown: projection.gravityDown))
    }

    /// Reads a `StandingCalibration` off one standing frame, by the definitions in `Core.StandingCalibration`:
    /// ankle→nose distance (mean of the two ankles), hip→knee + knee→ankle of the near leg, and each foot's
    /// heel→big-toe angle against the ground line (positive = toe higher than heel).
    static func calibration(from frame: PoseFrame, nearSide: BodySide, direction: TravelDirection, gravityDown: Vector2) -> StandingCalibration {
        var ankleToNose = 0.0
        if let nose = frame.position(.nose) {
            let ankles = [frame.position(.leftAnkle), frame.position(.rightAnkle)].compactMap { $0 }
            if !ankles.isEmpty {
                let mean = ankles.reduce(Vector2.zero, +) / Double(ankles.count)
                ankleToNose = nose.distance(to: mean)
            }
        }
        var legLength: Double?
        if let hip = frame.position(.hip(nearSide)), let knee = frame.position(.knee(nearSide)), let ankle = frame.position(.ankle(nearSide)) {
            legLength = hip.distance(to: knee) + knee.distance(to: ankle)
        }
        func footAngle(_ side: BodySide) -> Double? {
            guard let heel = frame.position(.heel(side)), let toe = frame.position(.bigToe(side)),
                  let forward = Angles.forwardAxis(gravityDown: gravityDown, direction: direction) else { return nil }
            let line = toe - heel
            return Angles.degrees(fromRadians: atan2(-line.dot(gravityDown.normalized), line.dot(forward)))
        }
        return StandingCalibration(ankleToNosePixels: ankleToNose, legLengthPixels: legLength,
                                   standingFootAngleLeftDegrees: footAngle(.left), standingFootAngleRightDegrees: footAngle(.right))
    }

    func captureMetadata(projection: SideCameraProjection, firstNearSide: BodySide, calibration: StandingCalibration) -> CaptureMetadata {
        let tier = FPSTier(fps: config.fps)
        let runnerShare = config.runnerHeightMeters * projection.pixelsPerMeter / config.imageSize.height
        let quality = CaptureQuality(
            perpendicularity: max(0, 1 - abs(config.cameraYawDegrees) / Self.yawForZeroPerpendicularity),
            frameRate: CaptureQuality.frameRateTerm(for: tier),
            runnerSize: min(1, runnerShare / Self.runnerShareForFullSize),
            steadiness: 1)
        let fingerprint = CaptureFingerprint(view: config.view, environment: config.environment, fpsTier: tier, nearSide: firstNearSide,
                                             isImported: false, distanceBucketMeters: nil, lensHeightBucket: 0, deviceModel: "Synthetic")
        return CaptureMetadata(
            id: Samples.uuid(seed: config.seed),
            capturedAt: SyntheticRunner.referenceCaptureDate,
            view: config.view,
            environment: config.environment,
            nominalFPS: config.fps,
            resolution: config.imageSize,
            durationSeconds: config.durationSeconds,
            isImported: false,
            treadmillBeltSpeedMetersPerSecond: config.environment == .treadmill ? config.speedMetersPerSecond : nil,
            gravityDown: projection.gravityDown,
            hasMeasuredGravity: true,
            calibration: config.includeStandingCalibration ? calibration : nil,
            quality: quality,
            fingerprint: fingerprint,
            fatigueState: .unspecified,
            shoeID: nil)
    }
}
