import Core
import Foundation

/// Ready-made runners. Each one moves ITS target metric(s) out of the spec's typical band for its speed and is
/// otherwise as ordinary as rigid-leg kinematics allow. Start from one and change fields as needed:
/// `var config = SyntheticRunnerConfig.overstrider; config.fps = 120`.
extension SyntheticRunnerConfig {
    /// The default: a treadmill runner at 3.3 m/s whose every metric sits inside the typical bands.
    public static var typical: SyntheticRunnerConfig { SyntheticRunnerConfig() }

    /// A typical runner at another speed. Cadence and contact time stay inside the spec's speed-aware bands
    /// (§4; linearly interpolated between 2.5 and 5.0 m/s, held constant below 2.5 m/s): cadence near the middle
    /// of its band, contact time in the lower-middle at higher speeds (285 / 250 / 215 / 182 ms at
    /// 2.5 / 3.3 / 4.0 / 5.0 m/s). The landing point and the knee flexion at contact move with speed so the
    /// contact length stays within a rigid leg's reach. Above 5.0 m/s, where the spec has no band, the contact
    /// LENGTH is held (contact time ∝ 1/speed) and cadence keeps rising by 8 spm per m/s (capped at 230).
    /// For the default 1.75 m runner, 1.0–11.3 m/s can be generated. Just below 1 m/s the hip barely passes over
    /// the foot during the 285 ms contact, the late stance cannot be performed and `generate()` throws
    /// `infeasibleKinematics`; from 11.4 m/s the contact time falls below the 80 ms a configuration may ask for
    /// and it throws `invalidConfiguration`.
    public static func typical(speed: Double) -> SyntheticRunnerConfig {
        var config = SyntheticRunnerConfig()
        config.speedMetersPerSecond = speed
        let speeds = [2.5, 3.3, 4.0, 5.0]
        config.cadenceSPM = Interpolation.piecewiseLinear(at: speed, xs: speeds, ys: [163.5, 170, 179, 187]) ?? config.cadenceSPM
        config.contactTimeMs = Interpolation.piecewiseLinear(at: speed, xs: speeds, ys: [285, 250, 215, 182]) ?? config.contactTimeMs
        config.footLandingFractionOfLegLength = Interpolation.piecewiseLinear(at: speed, xs: speeds, ys: [0.14, 0.15, 0.17, 0.20])
            ?? config.footLandingFractionOfLegLength
        config.kneeFlexionAtICDegrees = Interpolation.piecewiseLinear(at: speed, xs: speeds, ys: [15, 15, 16, 18]) ?? config.kneeFlexionAtICDegrees
        if speed > 5 {
            config.contactTimeMs = 182 * 5 / speed
            config.cadenceSPM = min(230, 187 + 8 * (speed - 5))
        }
        return config
    }

    /// Reaches far ahead of the hips: S2 > 30 %LL, S3 > 12°, cadence below the band.
    /// A rigid leg planted that far ahead also has to fold more in mid-stance, so S5 is high as well.
    public static var overstrider: SyntheticRunnerConfig {
        var config = SyntheticRunnerConfig()
        config.cadenceSPM = 156
        config.contactTimeMs = 270
        config.footLandingFractionOfLegLength = 0.32
        config.kneeFlexionAtICDegrees = 11
        config.footStrikeAngleDegrees = 22
        return config
    }

    /// Large vertical oscillation (12 cm; band 6–10 cm) and a correspondingly high vertical ratio (≈ 10.3 %).
    public static var bouncy: SyntheticRunnerConfig {
        var config = SyntheticRunnerConfig()
        config.verticalOscillationCm = 12
        config.contactTimeMs = 235
        config.footLandingFractionOfLegLength = 0.13
        config.kneeFlexionAtICDegrees = 13
        return config
    }

    /// Lands on a nearly straight knee: S4 < 8°.
    public static var stiffLanding: SyntheticRunnerConfig {
        var config = SyntheticRunnerConfig()
        config.kneeFlexionAtICDegrees = 6
        config.footLandingFractionOfLegLength = 0.12
        config.footStrikeAngleDegrees = 20
        config.contactTimeMs = 235
        return config
    }

    /// Toe-first landing (S9 below −1.6°, pattern forefoot), close to the hips, with a quicker cadence.
    public static var forefoot: SyntheticRunnerConfig {
        var config = SyntheticRunnerConfig()
        config.footStrikeAngleDegrees = -8
        config.footLandingFractionOfLegLength = 0.12
        config.kneeFlexionAtICDegrees = 20
        config.cadenceSPM = 176
        config.contactTimeMs = 235
        return config
    }

    /// The trunk leans backward (S6 below the 3–12° band, negative).
    public static var backwardLean: SyntheticRunnerConfig {
        var config = SyntheticRunnerConfig()
        config.trunkLeanDegrees = -3
        return config
    }

    /// A typical runner on a treadmill at the given belt speed.
    public static func treadmill(beltSpeed: Double) -> SyntheticRunnerConfig {
        var config = typical(speed: beltSpeed)
        config.environment = .treadmill
        return config
    }

    /// Outdoors, two passes in opposite directions: the first shows the right side, the second the left.
    public static var outdoorOutAndBack: SyntheticRunnerConfig {
        var config = SyntheticRunnerConfig()
        config.environment = .outdoor
        config.passCount = 2
        config.alternatingDirections = true
        return config
    }

    /// An easy 2.5 m/s (6:40 /km), typical for that speed.
    public static var slow: SyntheticRunnerConfig { typical(speed: 2.5) }

    /// A quick 5.0 m/s (3:20 /km), typical for that speed. (Its vertical ratio, about 5 %, is below the spec's
    /// 6–10 % band, which is not speed-aware.)
    public static var fast: SyntheticRunnerConfig { typical(speed: 5.0) }

    /// The default runner seen by a realistic detector: 2.5 px keypoint noise (more on the far side), jittering
    /// confidences, 2 % of joints and 1 % of frames missing.
    public static var noisy: SyntheticRunnerConfig {
        var config = SyntheticRunnerConfig()
        config.keypointNoisePixels = 2.5
        config.farSideNoiseMultiplier = 1.5
        config.confidenceJitter = 0.05
        config.jointDropoutProbability = 0.02
        config.frameDropoutProbability = 0.01
        return config
    }

    /// The default runner filmed with the camera turned away from perpendicular by `degrees`.
    public static func yawed(degrees: Double) -> SyntheticRunnerConfig {
        var config = SyntheticRunnerConfig()
        config.cameraYawDegrees = degrees
        return config
    }
}
