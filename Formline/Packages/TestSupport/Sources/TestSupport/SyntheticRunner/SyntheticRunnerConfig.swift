import Core
import Foundation

/// Everything that defines a synthetic clip. Every field has a default, and decoding accepts JSON with any
/// subset of the keys (missing keys keep their defaults), so stored configurations survive new fields.
///
/// Gait targets (`cadenceSPM`, `kneeFlexionAtICDegrees`, …) are what the model aims for. What it actually did is
/// measured on the finished model and reported in `SyntheticGroundTruth.values` — compare against that, never
/// against the configuration.
public struct SyntheticRunnerConfig: Codable, Sendable, Equatable {
    // MARK: Scene

    /// Only `.side` is modelled; `.rear` makes `generate()` throw `SyntheticRunnerError.viewNotImplemented`.
    public var view: CameraView = .side
    /// Treadmill (one pass, the runner stays in frame) or outdoor (the runner crosses the frame `passCount` times).
    public var environment: CaptureEnvironment = .treadmill
    /// Frame rate of the clip, frames per second (at most 1000).
    public var fps: Double = 240
    /// Length of the clip, seconds (at most 600).
    public var durationSeconds: TimeInterval = 10
    /// Upright image size in pixels.
    public var imageSize = PixelSize(width: 1920, height: 1080)
    /// Image scale in the runner's plane. `nil` = treadmill: the runner fills 55 % of the frame height;
    /// outdoor: the frame is 10 m wide.
    public var pixelsPerMeter: Double?

    // MARK: Runner and gait targets

    /// Standing height, metres (1.0…2.3).
    public var runnerHeightMeters: Double = 1.75
    /// Floor→hip length. `nil` = 0.53 × height (the same rule as `RunnerProfile`).
    public var legLengthMetersOverride: Double?
    /// Running speed; on a treadmill this is the belt speed.
    public var speedMetersPerSecond: Double = 3.3
    /// Steps per minute, both feet (100…260).
    public var cadenceSPM: Double = 170
    /// Mean ground contact time of the two feet, milliseconds (80…500). Must leave a flight phase at the cadence.
    public var contactTimeMs: Double = 250
    /// Knee flexion at initial contact, degrees (0 = straight), for the mean landing distance. The leg cannot
    /// land straighter than about 2.3° (below that `generate()` throws `infeasibleKinematics`); below about 3° the
    /// landing point is brought to rest within the last 2 ms before contact, which any camera sees as an impact.
    public var kneeFlexionAtICDegrees: Double = 15
    /// Steered through the shape of the pelvis path. A rigid leg leaves little freedom here: the reachable range
    /// is only about 2° below to 3° above what the other targets imply, and the nearest reachable value is used.
    public var peakStanceKneeFlexionDegrees: Double = 44
    /// Mean forward lean of hipMid→shoulderMid. Negative leans backward.
    public var trunkLeanDegrees: Double = 7
    /// Peak-to-peak oscillation of the lean at step frequency.
    public var trunkLeanOscillationDegrees: Double = 2
    /// Peak-to-trough travel of hipMid within a step, centimetres.
    public var verticalOscillationCm: Double = 8
    /// Sole (heel→toe) angle against the ground at initial contact; positive = heel first, 0 = flat, negative = toe first.
    public var footStrikeAngleDegrees: Double = 16
    /// Heel x − hipMid x at initial contact, as a fraction of leg length (0.15 = 15 %LL).
    public var footLandingFractionOfLegLength: Double = 0.15
    /// Mean included elbow angle ∠(shoulder, elbow, wrist) and its peak-to-peak range over a stride.
    public var elbowAngleDegrees: Double = 90
    /// Peak-to-peak change of the included elbow angle over a stride (0…180).
    public var elbowAngleRangeDegrees: Double = 25
    /// Peak-to-peak swing of the upper arm about the shoulder.
    public var armSwingDegrees: Double = 50

    // MARK: Left/right asymmetry (left minus right)

    /// Left contact time minus right contact time. The mean stays `contactTimeMs`.
    public var contactTimeAsymmetryMs: Double = 0
    /// Left landing distance minus right, as a fraction of leg length. The mean stays `footLandingFractionOfLegLength`.
    /// Knee flexion at contact follows from leg geometry, so it becomes asymmetric too.
    public var footLandingAsymmetryFraction: Double = 0

    // MARK: Clip layout

    /// Where in the stride the clip starts, 0…1 (the first left contact is at `stridePhaseOffset × stride time`).
    public var stridePhaseOffset: Double = 0.15
    /// Outdoor: direction of the first pass. `.leftToRight` shows the runner's right side.
    public var firstPassDirection: TravelDirection = .leftToRight
    /// Treadmill: the body side facing the camera (`.right` = the runner faces image-right).
    public var treadmillNearSide: BodySide = .right
    /// Outdoor: number of passes through the frame.
    public var passCount: Int = 2
    /// Outdoor: out-and-back, so every other pass runs the opposite way and shows the other body side.
    public var alternatingDirections: Bool = true
    /// Outdoor: time with nobody in frame between passes. With more than one pass it must span at least two frames.
    public var gapSeconds: TimeInterval = 1.5
    /// Outdoor: time before the first pass enters the frame.
    public var leadInSeconds: TimeInterval = 0.25

    // MARK: Camera

    /// 0 = optical axis perpendicular to travel. Yaw foreshortens along-travel distances by cos(yaw) and shifts
    /// far-side joints sideways by (lateral separation × sin(yaw)); positive yaw moves them towards image-right.
    public var cameraYawDegrees: Double = 0
    /// Every point is rotated about the image centre by this angle (positive turns +x towards +y) and
    /// `CaptureMetadata.gravityDown` is rotated with it.
    public var cameraRollDegrees: Double = 0

    // MARK: Detector model

    /// Gaussian standard deviation added to each coordinate of each keypoint.
    public var keypointNoisePixels: Double = 0
    /// Far-side keypoints get `keypointNoisePixels × this`.
    public var farSideNoiseMultiplier: Double = 1
    /// Confidence of near-side and mid-line joints before jitter (0…1).
    public var nearConfidence: Double = 0.92
    /// Confidence of far-side joints before occlusion dips and jitter (0…1).
    public var farConfidence: Double = 0.65
    /// Share of a far limb joint's confidence lost while it is directly behind a near limb (0 = no dip).
    public var occlusionDipDepth: Double = 0.45
    /// Distance from the occluding limb at which the dip has faded to nothing.
    public var occlusionRadiusMeters: Double = 0.07
    /// Gaussian standard deviation added to each confidence (clamped to 0…1).
    public var confidenceJitter: Double = 0
    /// Probability that a whole frame has no detection.
    public var frameDropoutProbability: Double = 0
    /// Probability that a single joint is missing from a frame.
    public var jointDropoutProbability: Double = 0
    /// Carry heel, big toe and small toe for both feet (the FootPose keypoints).
    public var includeFootKeypoints: Bool = true
    /// Height of the heel KEYPOINT above the sole. Non-zero gives a non-zero standing foot angle, which S9 must subtract.
    public var heelKeypointLiftMeters: Double = 0
    /// Attach the standing calibration to `SyntheticRun.capture`.
    public var includeStandingCalibration: Bool = true
    /// Seeds keypoint noise, confidence jitter and dropouts. The motion itself has no randomness.
    public var seed: UInt64 = 20_240_601

    /// The default clip: `.typical`, a 10 s treadmill run at 3.3 m/s filmed at 240 fps.
    public init() {}

    // MARK: Codable (lenient: missing keys keep their defaults)

    /// Lenient decoding: any subset of the keys; missing keys keep their defaults.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func value<T: Decodable>(_ key: CodingKeys, _ fallback: T) throws -> T {
            try c.decodeIfPresent(T.self, forKey: key) ?? fallback
        }
        view = try value(.view, view)
        environment = try value(.environment, environment)
        fps = try value(.fps, fps)
        durationSeconds = try value(.durationSeconds, durationSeconds)
        imageSize = try value(.imageSize, imageSize)
        pixelsPerMeter = try c.decodeIfPresent(Double.self, forKey: .pixelsPerMeter)
        runnerHeightMeters = try value(.runnerHeightMeters, runnerHeightMeters)
        legLengthMetersOverride = try c.decodeIfPresent(Double.self, forKey: .legLengthMetersOverride)
        speedMetersPerSecond = try value(.speedMetersPerSecond, speedMetersPerSecond)
        cadenceSPM = try value(.cadenceSPM, cadenceSPM)
        contactTimeMs = try value(.contactTimeMs, contactTimeMs)
        kneeFlexionAtICDegrees = try value(.kneeFlexionAtICDegrees, kneeFlexionAtICDegrees)
        peakStanceKneeFlexionDegrees = try value(.peakStanceKneeFlexionDegrees, peakStanceKneeFlexionDegrees)
        trunkLeanDegrees = try value(.trunkLeanDegrees, trunkLeanDegrees)
        trunkLeanOscillationDegrees = try value(.trunkLeanOscillationDegrees, trunkLeanOscillationDegrees)
        verticalOscillationCm = try value(.verticalOscillationCm, verticalOscillationCm)
        footStrikeAngleDegrees = try value(.footStrikeAngleDegrees, footStrikeAngleDegrees)
        footLandingFractionOfLegLength = try value(.footLandingFractionOfLegLength, footLandingFractionOfLegLength)
        elbowAngleDegrees = try value(.elbowAngleDegrees, elbowAngleDegrees)
        elbowAngleRangeDegrees = try value(.elbowAngleRangeDegrees, elbowAngleRangeDegrees)
        armSwingDegrees = try value(.armSwingDegrees, armSwingDegrees)
        contactTimeAsymmetryMs = try value(.contactTimeAsymmetryMs, contactTimeAsymmetryMs)
        footLandingAsymmetryFraction = try value(.footLandingAsymmetryFraction, footLandingAsymmetryFraction)
        stridePhaseOffset = try value(.stridePhaseOffset, stridePhaseOffset)
        firstPassDirection = try value(.firstPassDirection, firstPassDirection)
        treadmillNearSide = try value(.treadmillNearSide, treadmillNearSide)
        passCount = try value(.passCount, passCount)
        alternatingDirections = try value(.alternatingDirections, alternatingDirections)
        gapSeconds = try value(.gapSeconds, gapSeconds)
        leadInSeconds = try value(.leadInSeconds, leadInSeconds)
        cameraYawDegrees = try value(.cameraYawDegrees, cameraYawDegrees)
        cameraRollDegrees = try value(.cameraRollDegrees, cameraRollDegrees)
        keypointNoisePixels = try value(.keypointNoisePixels, keypointNoisePixels)
        farSideNoiseMultiplier = try value(.farSideNoiseMultiplier, farSideNoiseMultiplier)
        nearConfidence = try value(.nearConfidence, nearConfidence)
        farConfidence = try value(.farConfidence, farConfidence)
        occlusionDipDepth = try value(.occlusionDipDepth, occlusionDipDepth)
        occlusionRadiusMeters = try value(.occlusionRadiusMeters, occlusionRadiusMeters)
        confidenceJitter = try value(.confidenceJitter, confidenceJitter)
        frameDropoutProbability = try value(.frameDropoutProbability, frameDropoutProbability)
        jointDropoutProbability = try value(.jointDropoutProbability, jointDropoutProbability)
        includeFootKeypoints = try value(.includeFootKeypoints, includeFootKeypoints)
        heelKeypointLiftMeters = try value(.heelKeypointLiftMeters, heelKeypointLiftMeters)
        includeStandingCalibration = try value(.includeStandingCalibration, includeStandingCalibration)
        seed = try value(.seed, seed)
    }
}
