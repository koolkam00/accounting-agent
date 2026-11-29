import Core
import Foundation

/// **S4 Knee flexion at IC** — "180° − ∠(hip, knee, ankle)". Near-side steps, angle curve read at the exact
/// contact time. Stored as flexion (0° = straight); the included-angle display is the presenter's business.
struct KneeFlexionAtContactCalculator: MetricCalculator {
    let metrics: [MetricID] = [.kneeFlexionAtIC]

    func measure(in context: MeasurementContext) -> [RawMeasurement] {
        let angles = ContactSampler.sample(context, curves: KneeFlexionCurves.build(context), joints: KneeFlexionCurves.joints)
        guard angles.count > 0 else { return [.unavailable(.kneeFlexionAtIC, reasons: [.fewSteps])] }
        var measurement = RawMeasurement(metric: .kneeFlexionAtIC)
        measurement.samples = angles.samples
        measurement.validStepCount = angles.count
        measurement.keypointConfidence = angles.meanConfidence
        return [measurement]
    }
}
