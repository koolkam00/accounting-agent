import Core
import Foundation

/// Every tunable of gait analysis. Where spec §4.6 gives a number, the default IS that number and the comment
/// quotes it; the rest are engineering choices recorded in the GaitKit assumptions file.
///
/// Speeds are expressed relative to the runner, never in pixels: "leg lengths per second" uses the leg length
/// measured in the clip (median thigh + shank, pixels), and "share of running speed" uses the runner's speed over
/// the ground in pixels per second (hip travel outdoors, belt speed on a treadmill).
public struct GaitConfiguration: Sendable, Equatable {
    // MARK: Spec §4.6 numbers

    /// §4.6.3 "TO: the toe's (or ankle's) vertical velocity exceeds a threshold (configurable, default
    /// 0.5 leg-lengths/s)".
    public var toeOffVerticalSpeedLegLengthsPerSecond: Double = 0.5
    /// §4.6.3 "after ≥ 80 ms of stance".
    public var minimumStanceSeconds: TimeInterval = 0.080
    /// §4.6.4 "Discard steps where critical-frame keypoint confidence is < 0.3".
    public var minimumCriticalKeypointConfidence: Double = 0.3
    /// §4.6.4 "or the foot is outside the central 70 % of the frame width".
    public var centralFrameWidthFraction: Double = 0.70
    /// §4.6.6 "reject frames where thigh or shank length deviates by more than 12 % from the track median".
    public var boneLengthTolerance: Double = 0.12

    // MARK: Passes

    /// Outdoor: a gap in the timestamps longer than this means the runner left the frame (a new pass starts).
    public var passGapSeconds: TimeInterval = 0.25
    /// Outdoor: the hips must travel back by this share of the frame width before a turn-around inside the frame
    /// counts as a direction reversal.
    public var reversalTravelShareOfFrameWidth: Double = 0.08
    /// Stretches shorter than this are stray detections, not passes.
    public var minimumPassSeconds: TimeInterval = 0.2
    /// §4.6.5: when the two legs' mean keypoint confidences differ by less than this, the geometric prior
    /// (travelling or facing image-right shows the runner's right side) decides the near side.
    public var nearSideConfidenceTieMargin: Double = 0.05

    // MARK: Signals

    /// Keypoints below this confidence are treated as not detected when building event signals.
    public var minimumSampleConfidence: Double = 0.05
    /// Half-width of the Savitzky–Golay window in seconds; the window is `2·round(this × fps) + 1` frames
    /// (5 / 9 / 17 frames at 60 / 120 / 240 fps), so it spans the same time at every frame rate.
    public var savitzkyGolayHalfWindowSeconds: TimeInterval = 1.0 / 30.0
    /// Degree of the fitted polynomial. 2 smooths positions with a parabola and makes the velocity a least-squares slope.
    public var savitzkyGolayPolynomialOrder: Int = 2
    /// Missing samples are bridged by linear interpolation only across gaps up to this long.
    public var maximumInterpolatedGapSeconds: TimeInterval = 0.055
    /// FootPose keypoints drive the events only when heel and big toe are present in at least this share of frames.
    public var minimumFootKeypointCoverage: Double = 0.5

    // MARK: Initial contact (§4.6.2)

    /// "vertical velocity crosses ~0 from downward": the descent has stopped once it is slower than this.
    public var contactVerticalSpeedLegLengthsPerSecond: Double = 0.15
    /// "the foot's horizontal velocity drops toward ground speed", FootPose mode: the landing keypoint (heel, or
    /// toe when it lands first) moves over the ground slower than this share of running speed.
    public var footContactSpeedShareOfRunningSpeed: Double = 0.20
    /// The same criterion in ankle-only mode. The ankle is not the landing point: at a heel-first contact it is
    /// still carried forward by the foot rolling flat, so its threshold is higher.
    public var ankleContactSpeedShareOfRunningSpeed: Double = 0.40
    /// "at its local minimum vertical position": contact cannot be earlier than the moment the landing keypoint is
    /// within this many leg lengths of the lowest position it then settles at. It matters in ankle-only mode for
    /// toe-first landings, where the ankle stops moving forward before the foot touches down.
    public var contactHeightLegLengths: Double = 0.035
    /// A foot counts as swinging once it moves forward over the ground faster than this share of running speed.
    /// Every contact must be preceded by a swing, every toe-off is followed by one.
    public var swingSpeedShareOfRunningSpeed: Double = 0.75

    // MARK: Toe-off (§4.6.3)

    /// Ankle-only mode. The ankle already rises at heel-off, long before the toe leaves the ground, so the spec's
    /// vertical criterion alone reads about 100 ms early. When true (default) that criterion is kept as a gate and
    /// the toe-off itself is timed by the ankle's forward speed over the ground reaching
    /// `ankleToeOffSpeedShareOfRunningSpeed`. Set to false for the literal spec rule.
    public var refinesAnkleToeOffWithForwardSpeed: Bool = true
    /// The share of running speed the ankle's forward speed must reach for the refined ankle toe-off (1.0 would be
    /// "the foot is furthest behind the hips").
    public var ankleToeOffSpeedShareOfRunningSpeed: Double = 0.90

    // MARK: Plausibility (§4.6.4 `implausibleTiming`)

    /// A contact longer than this is not a running contact.
    public var maximumContactSeconds: TimeInterval = 0.5
    /// Step times (one contact to the next contact of the other foot) outside this range are implausible:
    /// 0.2–0.6 s is 300–100 steps per minute. Stride times are checked against twice these limits.
    public var minimumStepSeconds: TimeInterval = 0.2
    public var maximumStepSeconds: TimeInterval = 0.6
    /// Below this speed over the ground (leg lengths per second) the clip is not treated as running: no events.
    public var minimumRunningSpeedLegLengthsPerSecond: Double = 1.0

    // MARK: Treadmill belt

    /// Share of each ankle's lowest samples used to read the belt velocity off the planted feet.
    public var plantedFootSampleShare: Double = 0.10
    /// When the entered belt speed (through the scale) and the feet disagree by more than this share, the feet win
    /// for event detection: a planted foot must look stationary relative to whatever the belt really does.
    public var beltSpeedDisagreementTolerance: Double = 0.20

    // MARK: Scale (§4.1)

    /// §4.1 "Pixel height = ankle→nose distance + a head offset of 0.06 × height".
    public var headOffsetShareOfHeight: Double = 0.06
    /// Ankle joint height above the floor as a share of standing height (Winter's anthropometric table). The
    /// profile's leg length is floor→hip; the pixels measured in a clip are hip→knee→ankle.
    public var ankleHeightShareOfHeight: Double = 0.039
    /// Relative 1-sigma uncertainty reported with a standing-height scale that was corrected by the leg-length ratio.
    public var standingScaleRelativeUncertainty: Double = 0.03
    /// Standing calibration without leg pixels on either side: the distance correction cannot be applied.
    public var uncorrectedStandingScaleRelativeUncertainty: Double = 0.06
    /// Relative 1-sigma uncertainty of the no-calibration fallback (leg pixels against the profile's leg length).
    public var legLengthFallbackRelativeUncertainty: Double = 0.10

    public init() {}
}
