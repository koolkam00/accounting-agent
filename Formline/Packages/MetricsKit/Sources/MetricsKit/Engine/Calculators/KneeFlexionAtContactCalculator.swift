import Core
import Foundation

/// **S4 Knee flexion at IC** — "180° − ∠(hip, knee, ankle)". Near-side steps; read at the exact contact time
/// from the 1-€-smoothed keypoints with the event window (`EventWindow`). Stored as flexion (0° = straight);
/// the included-angle display is the presenter's business.
struct KneeFlexionAtContactCalculator: MetricCalculator {
    let metrics: [MetricID] = [.kneeFlexionAtIC]

    func measure(in context: MeasurementContext) -> [RawMeasurement] {
        let angles = ContactSampler.sample(context, curves: KneeFlexionCurves.build(context, smoothing: context.contactAngleSmoothing),
                                          joints: KneeFlexionCurves.joints)
        guard angles.count > 0 else { return [.unavailable(.kneeFlexionAtIC, reasons: context.reasonsForNoSamples(nearSideOnly: true))] }
        var measurement = RawMeasurement(metric: .kneeFlexionAtIC)
        measurement.samples = angles.samples
        measurement.validStepCount = angles.count
        measurement.keypointConfidence = angles.meanConfidence
        return [measurement]
    }
}
