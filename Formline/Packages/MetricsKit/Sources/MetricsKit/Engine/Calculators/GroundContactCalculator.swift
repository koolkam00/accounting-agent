import Core
import Foundation

/// **S8 Ground contact time, duty factor [F]** — "TO − IC; stance ÷ stride time. ≥ 120 fps only; at 60 fps
/// labelled 'Estimate ±17 ms', capped low."
///
/// - Contacts of both feet count (far-leg steps count for timing).
/// - Duty factor needs the next contact of the same foot (the stride), as a percentage.
/// - Frame-rate rules are data (bands.json): high at 240 fps, medium at 120, an estimate capped low at 60, not
///   reported below. At an "estimate" frame rate the value carries `.estimatePlusMinus` and reason
///   `.contactTimeEstimate`, and no bootstrap interval (the "±" already says how coarse it is).
/// - Without FootPose keypoints the events came from the ankle: `.ankleFallback`, capped low, `.noFootModel`.
struct GroundContactCalculator: MetricCalculator {
    let metrics: [MetricID] = [.groundContactTime, .dutyFactor]

    func measure(in context: MeasurementContext) -> [RawMeasurement] {
        var contactTimes = StepAccumulator()
        var dutyFactors = StepAccumulator()
        var strideTimes: [Double] = []
        for placed in context.validSteps {
            let step = placed.step
            guard let toeOff = step.toeOff, let contact = step.contactTime, contact > 0 else { continue }
            let confidence = (step.initialContact.keypointConfidence + toeOff.keypointConfidence) / 2
            contactTimes.add(contact * 1000, confidence: confidence)
            if let stride = step.strideTime, stride > contact {
                dutyFactors.add(100 * contact / stride, confidence: confidence)
                strideTimes.append(stride)
            }
        }
        let tier = context.conditions.fpsTier
        let estimate = context.catalog.estimatePlusMinus(for: .groundContactTime, fpsTier: tier)
        let fallback: [MetricAnnotation] = context.conditions.footModelAvailable ? [] : [.ankleFallback]

        var results: [RawMeasurement] = []
        if contactTimes.count > 0 {
            var measurement = RawMeasurement(metric: .groundContactTime)
            measurement.samples = contactTimes.samples
            measurement.validStepCount = contactTimes.count
            measurement.keypointConfidence = contactTimes.meanConfidence
            measurement.annotations = fallback
            if let estimate {
                measurement.annotations.append(.estimatePlusMinus(estimate))
                measurement.frameRateReason = .contactTimeEstimate
                measurement.suppressesInterval = true
            }
            results.append(measurement)
        } else {
            results.append(.unavailable(.groundContactTime, reasons: [.fewSteps]))
        }

        if dutyFactors.count > 0 {
            var measurement = RawMeasurement(metric: .dutyFactor)
            measurement.samples = dutyFactors.samples
            measurement.validStepCount = dutyFactors.count
            measurement.keypointConfidence = dutyFactors.meanConfidence
            measurement.annotations = fallback
            if estimate != nil {
                measurement.frameRateReason = .contactTimeEstimate
                measurement.suppressesInterval = true
            }
            // Duty factor has no band of its own. Its spread is judged against the contact-time band expressed
            // in duty-factor points: band width ÷ stride time.
            if let band = context.catalog.populationBand(for: .groundContactTime, speed: context.speed.metersPerSecond),
               let stride = Stats.median(strideTimes), stride > 0 {
                measurement.variabilityScale = 100 * (band.primary.width / 1000) / stride
            }
            results.append(measurement)
        } else {
            results.append(.unavailable(.dutyFactor, reasons: [.fewSteps]))
        }
        return results
    }
}
