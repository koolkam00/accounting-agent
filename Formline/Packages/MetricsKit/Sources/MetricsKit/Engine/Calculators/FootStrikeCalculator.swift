import Core
import Foundation

/// **S9 Foot strike angle + pattern [F]** — "heel→toe vs the ground line at IC, minus the standing angle.
/// RFS > 8°, MFS −1.6…8°, FFS < −1.6°".
///
/// - Needs FootPose heel and big-toe keypoints; without them the metric is not reported (`.noFootModel`). The
///   frame-rate rule (≥ 120 fps, else not reported) is data in bands.json and applied by the confidence model.
/// - Positive = toe higher than heel (heel-first landing). The ground line is perpendicular to gravity.
/// - The standing foot angle of the same foot (from calibration) is subtracted. Without it nothing is
///   subtracted and the value is downgraded with reason `.noStandingCalibration`.
/// - The pattern is descriptive. No pattern is correct; the status is always `typical` and nothing in the app
///   recommends switching.
/// - Read at the exact contact time with the event window (`EventWindow`), not the 8 Hz low-pass: the foot goes
///   flat within a few hundredths of a second of landing, so a low-pass pulls every strike angle toward flat
///   (by up to 2.8° on the synthetic runner).
struct FootStrikeCalculator: MetricCalculator {
    let metrics: [MetricID] = [.footStrikeAngle]

    func measure(in context: MeasurementContext) -> [RawMeasurement] {
        guard context.conditions.footModelAvailable else {
            return [.unavailable(.footStrikeAngle, reasons: [.noFootModel])]
        }
        let series = context.series
        let curves = context.curves(smoothing: context.contactAngleSmoothing) { pass, index in
            guard let side = pass.nearSide,
                  let heel = series.position(.heel(side), at: index),
                  let toe = series.position(.bigToe(side), at: index) else { return nil }
            let sole = toe - heel
            let rise = 0 - sole.dot(pass.down)
            let run = sole.dot(pass.forward)
            guard rise != 0 || run != 0 else { return nil }
            return Angles.degrees(fromRadians: atan2(rise, run))
        }
        let calibration = context.capture.calibration
        var missingStandingAngle = false
        let angles = ContactSampler.sample(context, curves: curves, joints: { [.heel($0), .bigToe($0)] }) { angle, step in
            guard let standing = calibration?.standingFootAngle(step.side), standing.isFinite else {
                missingStandingAngle = true
                return angle
            }
            return angle - standing
        }
        guard angles.count > 0 else { return [.unavailable(.footStrikeAngle, reasons: context.reasonsForNoSamples(nearSideOnly: true))] }
        var measurement = RawMeasurement(metric: .footStrikeAngle)
        measurement.samples = angles.samples
        measurement.validStepCount = angles.count
        measurement.keypointConfidence = angles.meanConfidence
        measurement.hasStandingReference = !missingStandingAngle
        return [measurement]
    }
}
