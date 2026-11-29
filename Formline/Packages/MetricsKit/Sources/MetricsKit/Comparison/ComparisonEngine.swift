import Core
import Foundation

/// Compares two sessions metric by metric and gives each a verdict (spec §4.7):
/// - comparable and |Δ| > MDC → `realChange`;
/// - comparable and |Δ| ≤ MDC → `withinNoise`;
/// - otherwise `notComparable`;
/// - a low-confidence (or missing) value in either session → no verdict.
///
/// The MDC ("smallest real change") comes from bands.json. Where it depends on frame rate (S8) the LOWER of the
/// two sessions' tiers is used, i.e. the larger MDC. A metric without an MDC prior gets no verdict.
public struct ComparisonEngine: Sendable {
    public let bands: BandsCatalog
    public let comparability: ComparabilityEvaluator

    /// - Parameter bands: source of the MDC priors.
    public init(bands: BandsCatalog) {
        self.init(bands: bands, comparability: ComparabilityEvaluator())
    }

    public init(bands: BandsCatalog, comparability: ComparabilityEvaluator) {
        self.bands = bands
        self.comparability = comparability
    }

    /// One row per metric present in either session, in catalog order, with `delta = after − before`.
    public func compare(before: SessionAnalysis, after: SessionAnalysis) -> SessionComparison {
        let assessment = comparability.assess(before, after)
        let tier = min(before.capture.fpsTier, after.capture.fpsTier)
        var comparisons: [MetricComparison] = []
        for metric in MetricID.allCases {
            let earlier = before.value(for: metric)
            let later = after.value(for: metric)
            guard earlier != nil || later != nil else { continue }
            let earlierValue = earlier?.isReported == true ? earlier?.value : nil
            let laterValue = later?.isReported == true ? later?.value : nil
            var delta: Double?
            if let earlierValue, let laterValue { delta = laterValue - earlierValue }
            let mdc = bands.minimumDetectableChange(for: metric, fpsTier: tier)
            let verdict = Self.verdict(delta: delta, beforeTier: earlier?.confidence.tier, afterTier: later?.confidence.tier,
                                       isComparable: assessment.isComparable, minimumDetectableChange: mdc)
            comparisons.append(MetricComparison(metric: metric, before: earlierValue, after: laterValue, delta: delta,
                                                minimumDetectableChange: mdc, verdict: verdict))
        }
        return SessionComparison(beforeSessionID: before.id, afterSessionID: after.id, comparability: assessment, metrics: comparisons)
    }

    /// The verdict rule on its own.
    ///
    /// - No verdict (`nil`) when a value is missing or below `medium` confidence in either session — checked
    ///   first, so a low-confidence metric never even reads "not comparable".
    /// - `notComparable` when the sessions are not comparable.
    /// - No verdict when the metric has no MDC prior: without a "smallest real change" nothing can be called real.
    /// - Otherwise `realChange` when |Δ| is strictly greater than the MDC, else `withinNoise`.
    public static func verdict(delta: Double?, beforeTier: ConfidenceTier?, afterTier: ConfidenceTier?, isComparable: Bool,
                               minimumDetectableChange: Double?) -> ComparisonVerdict? {
        guard let delta, delta.isFinite, let beforeTier, let afterTier, beforeTier >= .medium, afterTier >= .medium else { return nil }
        guard isComparable else { return .notComparable }
        guard let mdc = minimumDetectableChange, mdc.isFinite, mdc > 0 else { return nil }
        return abs(delta) > mdc ? .realChange : .withinNoise
    }
}
