import Core
import Foundation

/// The "Confidence rules" column of the spec's metric tables (§4.2, §4.3), as data. Every field is optional:
/// a rule that is absent does not apply. `ConfidenceModel` applies them after the §4.7 score.
///
/// Ceilings (`ceiling…`, `withoutFootModel`) limit the tier; "downgrade" rules lower it by one tier (never below
/// `low`); "required" rules withhold the value (`notReported`).
public struct ConfidenceRules: Codable, Sendable, Equatable {
    /// The best tier the row allows, e.g. "medium" for S5. Absent = `high`.
    public var ceiling: ConfidenceTier?
    /// Ceiling per frame-rate tier (keys are `FPSTier` raw values), e.g. S8: high @240, medium @120.
    public var ceilingByFrameRate: [String: ConfidenceTier]?
    /// Ceiling per capture environment (keys are `CaptureEnvironment` raw values), e.g. S11.
    public var ceilingByEnvironment: [String: ConfidenceTier]?
    /// Ceiling when FootPose heel/toe keypoints are unavailable ([F] metrics: S2 and S8 `low`, S9 `notReported`).
    public var withoutFootModel: ConfidenceTier?
    /// S2: "downgrade on perpendicularity".
    public var downgradeOnPoorPerpendicularity: Bool?
    /// S2: "downgrade on hip uncertainty" — mean hip keypoint confidence below this.
    public var hipConfidenceBelow: Double?
    /// S6: "downgrade if shoulder conf < 0.5".
    public var shoulderConfidenceBelow: Double?
    /// R1: "requires hip keypoint confidence ≥ 0.6" — below it the value is not reported.
    public var requiredHipConfidence: Double?
    /// The quantity is measured against gravity (or along travel), so an unknown gravity vector downgrades it.
    public var usesGravity: Bool?
    /// The quantity needs the pixel→metre scale, so an uncertain scale downgrades it.
    public var usesScale: Bool?
    /// The quantity subtracts a standing-calibration baseline (S9 foot angle, R1 pelvis angle).
    public var needsStandingCalibration: Bool?
    /// S13: "notReported if one direction".
    public var requiresBothDirections: Bool?

    public init(ceiling: ConfidenceTier? = nil, ceilingByFrameRate: [String: ConfidenceTier]? = nil,
                ceilingByEnvironment: [String: ConfidenceTier]? = nil, withoutFootModel: ConfidenceTier? = nil,
                downgradeOnPoorPerpendicularity: Bool? = nil, hipConfidenceBelow: Double? = nil,
                shoulderConfidenceBelow: Double? = nil, requiredHipConfidence: Double? = nil, usesGravity: Bool? = nil,
                usesScale: Bool? = nil, needsStandingCalibration: Bool? = nil, requiresBothDirections: Bool? = nil) {
        self.ceiling = ceiling
        self.ceilingByFrameRate = ceilingByFrameRate
        self.ceilingByEnvironment = ceilingByEnvironment
        self.withoutFootModel = withoutFootModel
        self.downgradeOnPoorPerpendicularity = downgradeOnPoorPerpendicularity
        self.hipConfidenceBelow = hipConfidenceBelow
        self.shoulderConfidenceBelow = shoulderConfidenceBelow
        self.requiredHipConfidence = requiredHipConfidence
        self.usesGravity = usesGravity
        self.usesScale = usesScale
        self.needsStandingCalibration = needsStandingCalibration
        self.requiresBothDirections = requiresBothDirections
    }

    /// No rule applies.
    public static let none = ConfidenceRules()

    /// Ceiling for a frame-rate tier; `nil` when the row has no frame-rate rule.
    public func ceiling(for tier: FPSTier) -> ConfidenceTier? {
        ceilingByFrameRate?[tier.rawValue]
    }

    /// Ceiling for an environment; `nil` when the row has no environment rule.
    public func ceiling(for environment: CaptureEnvironment) -> ConfidenceTier? {
        ceilingByEnvironment?[environment.rawValue]
    }

    /// The best tier this row can reach under ideal conditions (best frame rate, best environment, FootPose
    /// available). A conditional rule only "lowers" confidence when its ceiling is below this.
    public var bestAchievableTier: ConfidenceTier {
        var best = ceiling ?? .high
        if let byFrameRate = ceilingByFrameRate, let top = byFrameRate.values.max() { best = min(best, top) }
        if let byEnvironment = ceilingByEnvironment, let top = byEnvironment.values.max() { best = min(best, top) }
        return best
    }
}
