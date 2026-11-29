import Core
import Foundation

/// **S1 Cadence (spm)** — "count(IC) ÷ (t_lastIC − t_firstIC) × 60. ≥ 6 steps." See `CadenceEstimator` for how
/// contacts are counted. Both feet count; no keypoints other than the ones that decided the events are involved.
struct CadenceCalculator: MetricCalculator {
    let metrics: [MetricID] = [.cadence]

    func measure(in context: MeasurementContext) -> [RawMeasurement] {
        let cadence = context.cadence
        guard cadence.stepsPerMinute != nil else {
            return [.unavailable(.cadence, reasons: [.fewSteps])]
        }
        var measurement = RawMeasurement(metric: .cadence)
        // Steps ÷ time is the harmonic mean of the per-step cadences, so the bootstrap resamples whole steps.
        measurement.samples = cadence.perStepCadences
        measurement.statistic = .harmonicMean
        measurement.validStepCount = cadence.stepCount
        measurement.keypointConfidence = cadence.eventConfidence
        return [measurement]
    }
}
