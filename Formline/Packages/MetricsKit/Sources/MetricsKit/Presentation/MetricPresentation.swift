import Core
import Foundation

/// Display strings for one metric value. Strings only: no colours, no symbols, no SwiftUI. DesignSystem turns the
/// status and the confidence tier into chips with a text label and a symbol.
public struct MetricPresentation: Sendable, Equatable, Identifiable {
    public var metric: MetricID
    /// `MetricID.displayName`.
    public var title: String
    /// "172 spm", "165.0°", "3.3 in". `nil` when the metric is not reported.
    public var valueText: String?
    /// The number alone: "172".
    public var numberText: String?
    /// The unit alone: "spm", "°", "in".
    public var unitText: String?
    /// "±2 spm" (half-width of the 95 % interval), or "Estimate ±17 ms". `nil` when there is no interval.
    public var intervalText: String?
    /// A second reading of the same value: centimetres for S2, pace for speed. `nil` otherwise.
    public var secondaryText: String?
    /// "Typical for runners at your pace: 162–180 spm". `nil` without a band.
    public var bandText: String?
    /// The population band when the runner's own band is the primary one.
    public var secondaryBandText: String?
    /// Status label; `nil` when no status chip may be shown (not reported, low confidence, no band).
    public var statusText: String?
    /// "High confidence", …, "Not reported".
    public var confidenceText: String
    /// One line per confidence reason.
    public var reasonTexts: [String]
    /// One line per annotation ("Heel-first landing", "Measured from the ankle, …").
    public var annotationTexts: [String]
    /// "Evidence grade B/C" for a banded metric.
    public var evidenceGradeText: String?
    /// "180° is a straight leg." for joint angles shown in the included convention, and the flexion note otherwise.
    public var conventionNote: String?
    /// Everything above as sentences, for VoiceOver.
    public var spokenSummary: String

    public var id: MetricID { metric }

    public init(metric: MetricID, title: String, valueText: String?, numberText: String?, unitText: String?, intervalText: String?,
                secondaryText: String?, bandText: String?, secondaryBandText: String?, statusText: String?, confidenceText: String,
                reasonTexts: [String], annotationTexts: [String], evidenceGradeText: String?, conventionNote: String?,
                spokenSummary: String) {
        self.metric = metric
        self.title = title
        self.valueText = valueText
        self.numberText = numberText
        self.unitText = unitText
        self.intervalText = intervalText
        self.secondaryText = secondaryText
        self.bandText = bandText
        self.secondaryBandText = secondaryBandText
        self.statusText = statusText
        self.confidenceText = confidenceText
        self.reasonTexts = reasonTexts
        self.annotationTexts = annotationTexts
        self.evidenceGradeText = evidenceGradeText
        self.conventionNote = conventionNote
        self.spokenSummary = spokenSummary
    }
}

/// Display strings for one metric of a session comparison.
public struct ComparisonPresentation: Sendable, Equatable, Identifiable {
    public var metric: MetricID
    public var title: String
    public var beforeText: String?
    public var afterText: String?
    /// Signed change: "+14 ms", "−2.5°".
    public var deltaText: String?
    /// "Smallest real change: 12 ms".
    public var minimumDetectableChangeText: String?
    /// "Real change", "Within noise", "Not comparable"; `nil` when there is no verdict.
    public var verdictText: String?
    /// The sentence behind the verdict, or why there is none.
    public var verdictExplanation: String

    public var id: MetricID { metric }

    public init(metric: MetricID, title: String, beforeText: String?, afterText: String?, deltaText: String?,
                minimumDetectableChangeText: String?, verdictText: String?, verdictExplanation: String) {
        self.metric = metric
        self.title = title
        self.beforeText = beforeText
        self.afterText = afterText
        self.deltaText = deltaText
        self.minimumDetectableChangeText = minimumDetectableChangeText
        self.verdictText = verdictText
        self.verdictExplanation = verdictExplanation
    }
}
