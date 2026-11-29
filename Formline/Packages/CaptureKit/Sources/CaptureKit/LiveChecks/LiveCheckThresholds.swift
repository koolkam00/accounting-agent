import Core
import Foundation

/// Every number the live checks compare against, in one place. All are starting values chosen from geometry
/// and from what the analysis can tolerate; tune them against real footage.
public struct LiveCheckThresholds: Sendable, Equatable {
    // MARK: Phone level

    /// Roll (picture turned about the lens axis) up to which the phone counts as level, degrees. Roll is
    /// corrected later with the recorded gravity vector, so the limits are generous.
    public var levelPassRollDegrees = 3.0
    /// Roll beyond which the check fails.
    public var levelFailRollDegrees = 8.0
    /// Tilt (lens looking up or down) up to which the phone counts as level, degrees. Tilt is NOT corrected
    /// later: it stretches the runner top to bottom.
    public var levelPassTiltDegrees = 5.0
    /// Tilt beyond which the check fails.
    public var levelFailTiltDegrees = 10.0

    // MARK: Phone steady

    /// Steadiness score (see `SteadinessTracker`) at or above which the phone counts as propped up.
    public var steadyPassScore = 0.9
    /// Score below which the check fails (the phone is in a hand or wobbling).
    public var steadyFailScore = 0.7

    // MARK: Frame rate — "≥ 120 pass, 60 warn, lower fail"

    /// Slowest frame-rate tier that passes outright.
    public var frameRatePassTier = FPSTier.fps120
    /// Slowest tier that is still usable (with a warning: contact time becomes an estimate).
    public var frameRateWarnTier = FPSTier.fps60

    // MARK: Shutter and light

    /// Exposure at or below which fast-moving feet stay sharp: 1/500 s (a foot swinging at 8 m/s smears 1.6 cm).
    public var shutterPassSeconds = 1.0 / 500
    /// Exposure above which limbs blur badly: 1/120 s.
    public var shutterFailSeconds = 1.0 / 120
    /// ISO above which the picture is noisy enough to unsettle keypoints; turns a pass into a warning.
    public var isoWarnLevel = 1600.0

    // MARK: Runner visible

    /// Keypoints below this confidence are treated as not seen (the same floor the gait analysis uses for steps).
    public var minimumJointConfidence = 0.3
    /// Confident joints (of Vision's 19) needed before a detection counts as a person.
    public var minimumVisibleJoints = 8

    // MARK: Runner fully in frame

    /// Clear border the head top, the shoe soles and every joint must keep from the picture edge, as a share of
    /// the picture's width or height.
    public var frameMarginShare = 0.03

    // MARK: Runner size in frame (body height ÷ picture height), per environment

    /// Treadmill: the runner stays put, so they can fill the picture.
    public var treadmillSizePass: ClosedRange<Double> = 0.45...0.80
    public var treadmillSizeUsable: ClosedRange<Double> = 0.33...0.88
    /// Outdoor: the picture must also hold several steps of travel, so the runner is smaller.
    public var outdoorSizePass: ClosedRange<Double> = 0.28...0.60
    public var outdoorSizeUsable: ClosedRange<Double> = 0.20...0.75

    // MARK: Camera angle (side view: degrees away from perpendicular)

    /// Up to this the camera counts as square to the runner (along-travel distances shrink by under 1 %).
    public var anglePassDegrees = 8.0
    /// Beyond this the check fails (distances shrink by more than 6 %, joint angles are visibly distorted).
    public var angleFailDegrees = 20.0

    // MARK: Lens height (lens above or below the hips, as a share of body height)

    /// Within this the lens counts as at hip height (about ±21 cm for a 1.75 m runner).
    public var lensHeightPassShare = 0.12
    /// Beyond this the check fails.
    public var lensHeightFailShare = 0.30
    /// Without a field of view the tilt cannot be corrected for, so the check only answers when the phone is
    /// within this many degrees of level.
    public var lensHeightMaxUncorrectedTiltDegrees = 1.0

    // MARK: Things the runner types in

    /// Plausible standing heights, cm.
    public var plausibleHeightCm: ClosedRange<Double> = 100...230
    /// Plausible belt speeds, m/s (1.8–36 km/h).
    public var plausibleTreadmillSpeed: ClosedRange<Double> = 0.5...10

    // MARK: Storage

    /// Below this there may not be room for the clip (a 60 s clip at 240 fps is a few hundred megabytes).
    public var storageFailBytes: Int64 = 500_000_000
    /// Below this the phone is getting full.
    public var storageWarnBytes: Int64 = 2_000_000_000

    public init() {}

    /// The size ranges for an environment.
    public func sizeRanges(for environment: CaptureEnvironment) -> (pass: ClosedRange<Double>, usable: ClosedRange<Double>) {
        switch environment {
        case .treadmill: (treadmillSizePass, treadmillSizeUsable)
        case .outdoor: (outdoorSizePass, outdoorSizeUsable)
        }
    }
}
