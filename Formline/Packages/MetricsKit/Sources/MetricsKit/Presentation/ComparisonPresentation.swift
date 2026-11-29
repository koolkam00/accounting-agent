import Core
import Foundation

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
