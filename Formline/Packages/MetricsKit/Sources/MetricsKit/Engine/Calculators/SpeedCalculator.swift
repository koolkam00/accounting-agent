import Core
import Foundation

/// **S11 Speed, step length** — "overground: hipMid travel ÷ time (scaled); treadmill: entered belt speed.
/// Step length = speed ÷ (cadence/60)". Descriptive: no band, never a Focus.
///
/// Speed is not measured from steps, so its step-based confidence terms are neutral: (b) is 1, and (d) is 1
/// unless several passes disagree about the speed. The table ceiling does the rest: medium overground, high on
/// a treadmill.
struct SpeedCalculator: MetricCalculator {
    let metrics: [MetricID] = [.speed, .stepLength]

    /// Pass-to-pass spread of speed that counts as "completely inconsistent", as a share of the speed.
    /// 10 % is the difference at which two sessions stop being comparable (`ComparabilityEvaluator`).
    static let passSpeedSpreadScale = 0.10

    func measure(in context: MeasurementContext) -> [RawMeasurement] {
        let estimate = context.speed
        guard let speed = estimate.metersPerSecond else {
            let reasons = estimate.unavailableReasons.isEmpty ? [ConfidenceReason.speedUnknown] : estimate.unavailableReasons
            return [.unavailable(.speed, reasons: reasons), .unavailable(.stepLength, reasons: reasons)]
        }
        var speedMeasurement = RawMeasurement(metric: .speed)
        speedMeasurement.explicitValue = speed
        speedMeasurement.keypointConfidence = estimate.keypointConfidence
        speedMeasurement.stepsOverride = 1
        speedMeasurement.consistencyOverride = Self.passConsistency(estimate.passSpeeds)
        speedMeasurement.usesScale = estimate.usesScale

        let cadence = context.cadence
        guard let stepsPerMinute = cadence.stepsPerMinute, stepsPerMinute > 0 else {
            return [speedMeasurement, .unavailable(.stepLength, reasons: [.fewSteps])]
        }
        var stepLength = RawMeasurement(metric: .stepLength)
        // speed × step time, per step; their mean is speed ÷ (cadence / 60).
        stepLength.samples = cadence.stepTimes.map { 100 * speed * $0 }
        stepLength.statistic = .mean
        stepLength.validStepCount = cadence.stepCount
        stepLength.keypointConfidence = (cadence.eventConfidence + estimate.keypointConfidence) / 2
        stepLength.usesScale = estimate.usesScale
        stepLength.dependencies = [.speed, .cadence]
        // Step length has no band. Its spread is judged against the cadence band expressed as a step length.
        if let band = context.catalog.populationBand(for: .cadence, speed: speed) {
            stepLength.variabilityScale = (100 * speed / (stepsPerMinute / 60)) * band.primary.width / stepsPerMinute
        }
        return [speedMeasurement, stepLength]
    }

    /// 1 with fewer than two passes (nothing to compare); otherwise `1 − min(1, SD ÷ (10 % of the mean))`.
    static func passConsistency(_ passSpeeds: [Double]) -> Double {
        guard passSpeeds.count >= 2, let mean = Stats.mean(passSpeeds), mean > 0,
              let deviation = Stats.standardDeviation(passSpeeds) else { return 1 }
        return 1 - min(1, deviation / (passSpeedSpreadScale * mean))
    }
}
