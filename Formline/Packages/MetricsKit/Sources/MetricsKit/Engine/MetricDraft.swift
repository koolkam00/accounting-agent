import Core
import Foundation

/// A metric on its way from measurement to `MetricValue`.
struct MetricDraft: Sendable {
    var metric: MetricID
    var value: Double?
    var secondaryValue: Double?
    var interval95: ValueInterval?
    var iqr: Double?
    var validStepCount = 0
    var confidence: ConfidenceAssessment = .notReported([])
    var annotations: [MetricAnnotation] = []
    var dependencies: [MetricID] = []

    init(metric: MetricID) {
        self.metric = metric
    }

    init(metric: MetricID, unavailable reasons: [ConfidenceReason], validStepCount: Int = 0) {
        self.metric = metric
        self.validStepCount = validStepCount
        confidence = .notReported(reasons)
    }
}
