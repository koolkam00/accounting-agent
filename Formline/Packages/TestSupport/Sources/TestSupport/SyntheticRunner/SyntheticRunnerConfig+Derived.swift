import Core
import Foundation

extension SyntheticRunnerConfig {
    /// Treadmill default: the runner's height is this share of the frame height.
    public static let treadmillRunnerShareOfFrameHeight = 0.55
    /// Outdoor default: the frame spans this many metres along the direction of travel.
    public static let outdoorFrameWidthMeters = 10.0

    /// Image scale in the runner's plane: the explicit value, or the environment's default.
    public var resolvedPixelsPerMeter: Double {
        if let pixelsPerMeter { return pixelsPerMeter }
        switch environment {
        case .treadmill: return Self.treadmillRunnerShareOfFrameHeight * imageSize.height / runnerHeightMeters
        case .outdoor: return imageSize.width / Self.outdoorFrameWidthMeters
        }
    }

    /// Floor→hip length used for %LL: the override, or 0.53 × height.
    public var legLengthMeters: Double {
        legLengthMetersOverride ?? RunnerProfile.legLengthToHeightRatio * runnerHeightMeters
    }

    /// The profile a runner with this body would have entered.
    public var runnerProfile: RunnerProfile {
        RunnerProfile(heightCm: runnerHeightMeters * 100, legLengthCmOverride: legLengthMetersOverride.map { $0 * 100 },
                      displayName: "Synthetic runner")
    }

    /// Largest clip the generator accepts: 600 s at 1000 fps.
    public static let maximumFrameCount = 600_000

    /// Number of video frames in the clip (frames with nobody in view included). 0 for a meaningless duration or
    /// frame rate (negative, NaN, infinite) and never more than `maximumFrameCount`, so it is safe to read on a
    /// configuration that has not been validated.
    public var frameCount: Int {
        let frames = (durationSeconds * fps).rounded()
        guard frames.isFinite, frames > 0 else { return 0 }
        return Int(min(frames, Double(Self.maximumFrameCount)))
    }

    /// Rejects values that have no meaning before any kinematics are attempted.
    func validate() throws {
        func require(_ condition: Bool, _ message: String) throws {
            if !condition { throw SyntheticRunnerError.invalidConfiguration(message) }
        }
        let numbers: [(String, Double)] = [
            ("fps", fps), ("durationSeconds", durationSeconds), ("imageSize.width", imageSize.width), ("imageSize.height", imageSize.height),
            ("runnerHeightMeters", runnerHeightMeters), ("speedMetersPerSecond", speedMetersPerSecond), ("cadenceSPM", cadenceSPM),
            ("contactTimeMs", contactTimeMs), ("verticalOscillationCm", verticalOscillationCm),
            ("footLandingFractionOfLegLength", footLandingFractionOfLegLength), ("kneeFlexionAtICDegrees", kneeFlexionAtICDegrees),
            ("peakStanceKneeFlexionDegrees", peakStanceKneeFlexionDegrees), ("trunkLeanDegrees", trunkLeanDegrees),
            ("trunkLeanOscillationDegrees", trunkLeanOscillationDegrees), ("footStrikeAngleDegrees", footStrikeAngleDegrees),
            ("elbowAngleDegrees", elbowAngleDegrees), ("elbowAngleRangeDegrees", elbowAngleRangeDegrees), ("armSwingDegrees", armSwingDegrees),
            ("contactTimeAsymmetryMs", contactTimeAsymmetryMs), ("footLandingAsymmetryFraction", footLandingAsymmetryFraction),
            ("stridePhaseOffset", stridePhaseOffset), ("gapSeconds", gapSeconds), ("leadInSeconds", leadInSeconds),
            ("cameraYawDegrees", cameraYawDegrees), ("cameraRollDegrees", cameraRollDegrees), ("keypointNoisePixels", keypointNoisePixels),
            ("farSideNoiseMultiplier", farSideNoiseMultiplier), ("nearConfidence", nearConfidence), ("farConfidence", farConfidence),
            ("occlusionDipDepth", occlusionDipDepth), ("occlusionRadiusMeters", occlusionRadiusMeters), ("confidenceJitter", confidenceJitter),
            ("frameDropoutProbability", frameDropoutProbability), ("jointDropoutProbability", jointDropoutProbability),
            ("heelKeypointLiftMeters", heelKeypointLiftMeters),
            ("pixelsPerMeter", pixelsPerMeter ?? 1), ("legLengthMetersOverride", legLengthMetersOverride ?? 1),
        ]
        for (name, value) in numbers {
            try require(value.isFinite, "\(name) must be finite")
        }
        try require(fps > 0 && fps <= 1000, "fps must be in 0…1000")
        try require(durationSeconds > 0 && durationSeconds <= 600, "durationSeconds must be in 0…600")
        try require(imageSize.width >= 16 && imageSize.height >= 16, "imageSize must be at least 16 × 16")
        try require(runnerHeightMeters >= 1.0 && runnerHeightMeters <= 2.3, "runnerHeightMeters must be in 1.0…2.3")
        try require(legLengthMeters > 0.4 * runnerHeightMeters && legLengthMeters < 0.65 * runnerHeightMeters,
                    "leg length must be between 40 % and 65 % of height")
        try require(resolvedPixelsPerMeter > 0, "pixelsPerMeter must be positive")
        let runnerPixels = runnerHeightMeters * resolvedPixelsPerMeter
        try require(runnerPixels >= 2 && runnerPixels <= 100_000, "pixelsPerMeter must make the runner between 2 and 100000 pixels tall")
        try require(speedMetersPerSecond >= 0.5 && speedMetersPerSecond <= 12, "speedMetersPerSecond must be in 0.5…12")
        try require(cadenceSPM >= 100 && cadenceSPM <= 260, "cadenceSPM must be in 100…260")
        try require(contactTimeMs >= 80 && contactTimeMs <= 500, "contactTimeMs must be in 80…500")
        try require(contactTimeMs - abs(contactTimeAsymmetryMs) / 2 >= 40,
                    "contactTimeAsymmetryMs must leave each foot a contact time of at least 40 ms")
        try require(verticalOscillationCm > 0 && verticalOscillationCm <= 25, "verticalOscillationCm must be in 0…25")
        try require(kneeFlexionAtICDegrees >= 1 && kneeFlexionAtICDegrees <= 60, "kneeFlexionAtICDegrees must be in 1…60")
        try require(abs(footStrikeAngleDegrees) <= 35, "footStrikeAngleDegrees must be within ±35")
        try require(abs(trunkLeanDegrees) <= 40, "trunkLeanDegrees must be within ±40")
        try require(elbowAngleDegrees >= 30 && elbowAngleDegrees <= 175, "elbowAngleDegrees must be in 30…175")
        try require(elbowAngleRangeDegrees >= 0 && armSwingDegrees >= 0 && trunkLeanOscillationDegrees >= 0, "ranges must not be negative")
        try require(trunkLeanOscillationDegrees <= 30, "trunkLeanOscillationDegrees must be in 0…30")
        try require(armSwingDegrees <= 180 && elbowAngleRangeDegrees <= 180, "armSwingDegrees and elbowAngleRangeDegrees must be in 0…180")
        try require(passCount >= 1 && passCount <= 20, "passCount must be in 1…20")
        try require(gapSeconds >= 0 && leadInSeconds >= 0, "gapSeconds and leadInSeconds must not be negative")
        // Contract B3: passes are "separated by gaps with no detection". Without a gap the runner would leave the
        // frame and re-enter it in the same instant, and nothing in the track would separate the two passes.
        try require(environment == .treadmill || passCount == 1 || gapSeconds * fps >= 2,
                    "gapSeconds must leave at least two frames with nobody in view between outdoor passes")
        try require(abs(cameraYawDegrees) < 80, "cameraYawDegrees must be within ±80")
        try require(abs(cameraRollDegrees) <= 45, "cameraRollDegrees must be within ±45")
        try require(keypointNoisePixels >= 0 && farSideNoiseMultiplier >= 0 && confidenceJitter >= 0, "noise levels must not be negative")
        for (name, value) in [("nearConfidence", nearConfidence), ("farConfidence", farConfidence), ("occlusionDipDepth", occlusionDipDepth),
                              ("frameDropoutProbability", frameDropoutProbability), ("jointDropoutProbability", jointDropoutProbability)] {
            try require(value >= 0 && value <= 1, "\(name) must be in 0…1")
        }
        try require(occlusionRadiusMeters >= 0 && heelKeypointLiftMeters >= 0 && heelKeypointLiftMeters <= 0.05,
                    "occlusionRadiusMeters must not be negative and heelKeypointLiftMeters must be in 0…0.05")
    }

    /// Model inputs in SI units and radians.
    var modelParameters: SagittalRunnerParameters {
        let radians = Double.pi / 180
        return SagittalRunnerParameters(
            dimensions: BodyDimensions(height: runnerHeightMeters, legLengthOverride: legLengthMetersOverride),
            speed: speedMetersPerSecond,
            cadenceSPM: cadenceSPM,
            meanContactTime: contactTimeMs / 1000,
            contactTimeAsymmetry: contactTimeAsymmetryMs / 1000,
            kneeFlexionAtContact: kneeFlexionAtICDegrees * radians,
            peakStanceKneeFlexion: peakStanceKneeFlexionDegrees * radians,
            verticalOscillation: verticalOscillationCm / 100,
            strikePitch: footStrikeAngleDegrees * radians,
            meanLandingDistance: footLandingFractionOfLegLength * legLengthMeters,
            landingDistanceAsymmetry: footLandingAsymmetryFraction * legLengthMeters,
            trunkLean: trunkLeanDegrees * radians,
            trunkLeanOscillation: trunkLeanOscillationDegrees * radians,
            elbowAngle: elbowAngleDegrees * radians,
            elbowAngleRange: elbowAngleRangeDegrees * radians,
            armSwing: armSwingDegrees * radians,
            heelKeypointLift: heelKeypointLiftMeters,
            stridePhaseOffset: stridePhaseOffset
        )
    }
}
