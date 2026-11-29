import Core
import Foundation

/// **S2 Foot landing distance [F]** — "x(heel or ankle) − x(hipMid) at IC, along travel. cm and %LL. Median of
/// near-side steps."
///
/// - "Along travel" is the pass's forward axis (perpendicular to gravity), never the image x-axis.
/// - Positions are the 1-€-smoothed keypoints with the event window (`EventWindow`; this is a position read at
///   an event, not an angle curve), interpolated to the exact contact time.
/// - Canonical value is %LL (leg length = override or 0.53 × height); centimetres go in `secondaryValue`.
/// - Without FootPose keypoints the ankle stands in for the heel: annotated `.ankleFallback`, and the catalog
///   caps the tier at `low` with reason `.noFootModel`. Heel and ankle are never mixed within a clip.
struct FootLandingDistanceCalculator: MetricCalculator {
    let metrics: [MetricID] = [.footLandingDistance]

    func measure(in context: MeasurementContext) -> [RawMeasurement] {
        guard let scale = context.gait.scale, scale.metersPerPixel.isFinite, scale.metersPerPixel > 0,
              let legLengthCm = context.profile.legLengthCm, legLengthCm > 0 else {
            return [.unavailable(.footLandingDistance, reasons: [.scaleUncertain])]
        }
        let useHeel = context.conditions.footModelAvailable
        let series = context.series
        func footJoint(_ side: BodySide) -> JointName { useHeel ? .heel(side) : .ankle(side) }
        let curves = context.curves(smoothing: .eventWindow) { pass, index in
            guard let side = pass.nearSide, let foot = series.position(footJoint(side), at: index),
                  let hipMid = series.hipMid(at: index) else { return nil }
            return pass.along(foot) - pass.along(hipMid)
        }
        let centimetersPerPixel = scale.metersPerPixel * 100
        let centimeters = ContactSampler.sample(context, curves: curves, joints: { [footJoint($0), .leftHip, .rightHip] },
                                                transform: { pixels, _ in pixels * centimetersPerPixel })
        guard centimeters.count > 0 else {
            return [.unavailable(.footLandingDistance, reasons: context.reasonsForNoSamples(nearSideOnly: true))]
        }
        var hipConfidences: [Double] = []
        for placed in context.nearSideSteps {
            hipConfidences.append(series.confidence(of: [.leftHip, .rightHip], at: placed.step.initialContact.frameIndex).mean)
        }
        var measurement = RawMeasurement(metric: .footLandingDistance)
        measurement.samples = centimeters.samples.map { 100 * $0 / legLengthCm }
        measurement.secondaryValue = Stats.median(centimeters.samples)
        measurement.validStepCount = centimeters.count
        measurement.keypointConfidence = centimeters.meanConfidence
        measurement.hipConfidence = Stats.mean(hipConfidences)
        if !useHeel { measurement.annotations = [.ankleFallback] }
        return [measurement]
    }
}
