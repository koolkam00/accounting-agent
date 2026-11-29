import Core
import Foundation

/// **S6 Trunk lean** — "mean over stance of hipMid→shoulderMid vs gravity; + = forward".
///
/// One value per near-side step that has a toe-off: the time-weighted mean of the low-passed lean curve from
/// contact to toe-off. The lean is not a leg angle, but the rule "angle metrics use near-side steps only" is
/// applied to it too, so every angle in a session is drawn from the same steps.
struct TrunkLeanCalculator: MetricCalculator {
    let metrics: [MetricID] = [.trunkLean]

    private static let hips: [JointName] = [.leftHip, .rightHip]
    private static let shoulders: [JointName] = [.leftShoulder, .rightShoulder]

    func measure(in context: MeasurementContext) -> [RawMeasurement] {
        let series = context.series
        let curves = context.curves(smoothing: .lowPass) { pass, index in
            guard let hipMid = series.hipMid(at: index), let shoulderMid = series.shoulderMid(at: index) else { return nil }
            return Angles.angleFromVertical(segment: shoulderMid - hipMid, gravityDown: pass.down, forward: pass.forward)
        }
        var leans = StepAccumulator()
        var shoulderConfidences: [Double] = []
        for placed in context.nearSideSteps {
            let step = placed.step
            guard let toeOff = step.toeOff, toeOff.time > step.initialContact.time,
                  context.criticalConfidence(of: Self.hips + Self.shoulders, at: step.initialContact.frameIndex) != nil,
                  let lean = curves[placed.pass.index]?.mean(from: step.initialContact.time, to: toeOff.time) else { continue }
            let frames = min(step.initialContact.frameIndex, toeOff.frameIndex)...max(step.initialContact.frameIndex, toeOff.frameIndex)
            leans.add(lean, confidence: series.meanConfidence(of: Self.hips + Self.shoulders, frames: frames) ?? 0)
            if let shoulders = series.meanConfidence(of: Self.shoulders, frames: frames) { shoulderConfidences.append(shoulders) }
        }
        guard leans.count > 0 else { return [.unavailable(.trunkLean, reasons: context.reasonsForNoSamples(nearSideOnly: true))] }
        var measurement = RawMeasurement(metric: .trunkLean)
        measurement.samples = leans.samples
        measurement.validStepCount = leans.count
        measurement.keypointConfidence = leans.meanConfidence
        measurement.shoulderConfidence = Stats.mean(shoulderConfidences)
        return [measurement]
    }
}
