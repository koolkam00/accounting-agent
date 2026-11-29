import Core
import Foundation
import XCTest
@testable import MetricsKit

/// A calculator that reports fixed per-step values, to drive the engine's rules to exact thresholds.
struct StubCalculator: MetricCalculator {
    var samples: [MetricID: [Double]]
    var keypointConfidence = 0.95

    var metrics: [MetricID] { MetricID.allCases.filter { samples[$0] != nil } }

    func measure(in context: MeasurementContext) -> [RawMeasurement] {
        metrics.map { metric in
            var measurement = RawMeasurement(metric: metric)
            measurement.samples = samples[metric] ?? []
            measurement.validStepCount = measurement.samples.count
            measurement.keypointConfidence = keypointConfidence
            measurement.hipConfidence = keypointConfidence
            measurement.shoulderConfidence = keypointConfidence
            return measurement
        }
    }
}

/// A calculator that counts how often it is asked to measure. The counter is protected by `lock`.
final class SpyCalculator: MetricCalculator, @unchecked Sendable {
    let metrics: [MetricID]
    private let value: Double
    private let lock = NSLock()
    private var count = 0

    init(metrics: [MetricID], value: Double) {
        self.metrics = metrics
        self.value = value
    }

    var calls: Int {
        lock.lock()
        defer { lock.unlock() }
        return count
    }

    func measure(in context: MeasurementContext) -> [RawMeasurement] {
        lock.lock()
        count += 1
        lock.unlock()
        return metrics.map { metric in
            var measurement = RawMeasurement(metric: metric)
            measurement.samples = [Double](repeating: value, count: 8)
            measurement.validStepCount = 8
            measurement.keypointConfidence = 0.9
            measurement.hipConfidence = 0.9
            return measurement
        }
    }
}
