import Core
import Foundation

/// What one metric's calculator observed, as far as confidence is concerned.
public struct MetricEvidence: Sendable, Equatable {
    /// Term (a): mean keypoint confidence of the joints the metric uses, in its critical frames (0…1).
    public var keypointConfidence: Double
    /// Steps (or step intervals) that produced a value.
    public var validSteps: Int
    /// Per-step values in the metric's canonical unit, for term (d). Empty when the metric is not step-based.
    public var stepValues: [Double]
    /// The spread that counts as "completely inconsistent" for term (d), in the metric's unit.
    /// `nil` = the width of the metric's population band (see `ConfidenceModel.consistency`).
    public var variabilityScale: Double?
    /// Term (d) supplied directly (0…1) for quantities that are not step-based, e.g. an entered belt speed.
    public var consistencyOverride: Double?
    /// Term (b) supplied directly (0…1) for quantities that are not step-based.
    public var stepsOverride: Double?
    /// Mean hip keypoint confidence in the critical frames (S2, R1).
    public var hipConfidence: Double?
    /// Mean shoulder keypoint confidence in the critical frames (S6).
    public var shoulderConfidence: Double?
    /// False when this particular measurement did not need the pixel→metre scale (treadmill belt speed).
    public var usesScale: Bool
    /// False when a standing-calibration baseline the metric subtracts was missing.
    public var hasStandingReference: Bool
    /// Reason recorded when the frame-rate ceiling lowers the tier (`.contactTimeEstimate` for S8 at 60 fps).
    public var frameRateReason: ConfidenceReason
    /// Reasons the calculator found on its own (e.g. `.speedUnknown`); they do not change the tier.
    public var additionalReasons: [ConfidenceReason]

    public init(keypointConfidence: Double, validSteps: Int, stepValues: [Double] = [], variabilityScale: Double? = nil,
                consistencyOverride: Double? = nil, stepsOverride: Double? = nil, hipConfidence: Double? = nil,
                shoulderConfidence: Double? = nil, usesScale: Bool = true, hasStandingReference: Bool = true,
                frameRateReason: ConfidenceReason = .lowFps, additionalReasons: [ConfidenceReason] = []) {
        self.keypointConfidence = keypointConfidence
        self.validSteps = validSteps
        self.stepValues = stepValues
        self.variabilityScale = variabilityScale
        self.consistencyOverride = consistencyOverride
        self.stepsOverride = stepsOverride
        self.hipConfidence = hipConfidence
        self.shoulderConfidence = shoulderConfidence
        self.usesScale = usesScale
        self.hasStandingReference = hasStandingReference
        self.frameRateReason = frameRateReason
        self.additionalReasons = additionalReasons
    }
}
