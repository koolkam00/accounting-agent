import Core
import Foundation

/// **S3 Shank angle at IC** — "knee→ankle vs gravity; + = ankle ahead". Near-side steps, angle curve
/// (1-€ + zero-phase low-pass) read at the exact contact time.
struct ShankAngleCalculator: MetricCalculator {
    let metrics: [MetricID] = [.shankAngleAtIC]

    func measure(in context: MeasurementContext) -> [RawMeasurement] {
        let series = context.series
        let curves = context.curves(lowPass: true) { pass, index in
            guard let side = pass.nearSide,
                  let knee = series.position(.knee(side), at: index),
                  let ankle = series.position(.ankle(side), at: index) else { return nil }
            return Angles.angleFromVertical(segment: ankle - knee, gravityDown: pass.down, forward: pass.forward)
        }
        let angles = ContactSampler.sample(context, curves: curves, joints: { [.knee($0), .ankle($0)] })
        guard angles.count > 0 else { return [.unavailable(.shankAngleAtIC, reasons: [.fewSteps])] }
        var measurement = RawMeasurement(metric: .shankAngleAtIC)
        measurement.samples = angles.samples
        measurement.validStepCount = angles.count
        measurement.keypointConfidence = angles.meanConfidence
        return [measurement]
    }
}
