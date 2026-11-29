import Foundation

/// Body proportions the capture checks assume, as shares of standing height.
///
/// Segment ratios are Drillis & Contini as tabulated by Winter (*Biomechanics and Motor Control of Human
/// Movement*); the ankle→nose share is the one the spec's scale formula implies (§4.1: "pixel height =
/// ankle→nose distance + a head offset of 0.06 × height"). They are averages: a real runner can differ by
/// several percent, which is why everything derived from them is a gate or a confidence term, never a metric.
public enum CaptureAnthropometry {
    /// Standing ankle→nose distance ÷ height (spec §4.1).
    public static let ankleToNoseShareOfHeight = 0.94
    /// Distance between the two shoulder joints ÷ height.
    public static let shoulderWidthShareOfHeight = 0.259
    /// Distance between the two hip joints ÷ height.
    public static let hipWidthShareOfHeight = 0.191
    /// hipMid→shoulderMid ÷ height.
    public static let torsoShareOfHeight = 0.288
    /// Room to leave above the nose for the top of the head, ÷ height (0.06 by the spec formula, plus hair or a cap).
    public static let headAllowanceShareOfHeight = 0.08
    /// Room to leave below the ankle joint for the foot and shoe, ÷ height (ankle height is about 0.04).
    public static let footAllowanceShareOfHeight = 0.06
}
