import Core
import Foundation

/// **S5 Peak stance knee flexion** — "max of S4 over IC..TO". Near-side steps that have a toe-off; the maximum
/// is taken over the low-passed knee curve between the exact contact and toe-off times.
struct PeakStanceKneeFlexionCalculator: MetricCalculator {
    let metrics: [MetricID] = [.peakStanceKneeFlexion]

    func measure(in context: MeasurementContext) -> [RawMeasurement] {
        let curves = KneeFlexionCurves.build(context, smoothing: .lowPass)
        var peaks = StepAccumulator()
        for placed in context.nearSideSteps {
            let step = placed.step
            let joints = KneeFlexionCurves.joints(step.side)
            guard let toeOff = step.toeOff, toeOff.time > step.initialContact.time,
                  context.criticalConfidence(of: joints, at: step.initialContact.frameIndex) != nil,
                  let peak = curves[placed.pass.index]?.maximum(from: step.initialContact.time, to: toeOff.time) else { continue }
            let frames = min(step.initialContact.frameIndex, toeOff.frameIndex)...max(step.initialContact.frameIndex, toeOff.frameIndex)
            peaks.add(peak, confidence: context.series.meanConfidence(of: joints, frames: frames) ?? 0)
        }
        guard peaks.count > 0 else { return [.unavailable(.peakStanceKneeFlexion, reasons: context.reasonsForNoSamples(nearSideOnly: true))] }
        var measurement = RawMeasurement(metric: .peakStanceKneeFlexion)
        measurement.samples = peaks.samples
        measurement.validStepCount = peaks.count
        measurement.keypointConfidence = peaks.meanConfidence
        return [measurement]
    }
}
