import Core
import Foundation

/// Running sums for the things every per-step calculator collects.
struct StepAccumulator: Sendable {
    private(set) var samples: [Double] = []
    private(set) var confidences: [Double] = []

    mutating func add(_ sample: Double, confidence: Double) {
        guard sample.isFinite else { return }
        samples.append(sample)
        confidences.append(confidence)
    }

    var count: Int { samples.count }
    var meanConfidence: Double { Stats.mean(confidences) ?? 0 }
}
