import Core
import Foundation

/// **S7 Vertical oscillation, vertical ratio** — "per-step hipMid peak-to-trough (cm); ratio = VO ÷ step length × 100".
///
/// - A step runs from one initial contact to the next contact of the other foot; steps of both feet count
///   (this is a hip measure, not a leg angle).
/// - "Vertical" is along gravity. The hip-height curve gets the same zero-phase low-pass as the angle curves,
///   because a peak-to-trough range is biased upward by any noise left in the curve (see the assumptions file).
/// - Any linear drift of hip height within a pass is removed first: in steady running the hips are at the same
///   height at successive contacts of the same foot, so a remaining slope is ground slope or a residual tilt of
///   the gravity estimate. Overground, 1° of tilt would otherwise add about 2 cm per step.
/// - Needs the pixel→metre scale. No scale → not reported, reason `.scaleUncertain`.
struct VerticalOscillationCalculator: MetricCalculator {
    let metrics: [MetricID] = [.verticalOscillation, .verticalRatio]

    private static let hips: [JointName] = [.leftHip, .rightHip]

    func measure(in context: MeasurementContext) -> [RawMeasurement] {
        guard let scale = context.gait.scale, scale.metersPerPixel.isFinite, scale.metersPerPixel > 0 else {
            return [.unavailable(.verticalOscillation, reasons: [.scaleUncertain]),
                    .unavailable(.verticalRatio, reasons: [.scaleUncertain])]
        }
        let series = context.series
        var curves = context.curves(smoothing: context.settings.lowPassesHipHeight ? .lowPass : .none) { pass, index in
            series.hipMid(at: index).map { pass.height($0) }
        }
        for pass in context.passes {
            guard let curve = curves[pass.index] else { continue }
            curves[pass.index] = curve.detrended(slopePerSecond: Self.driftSlope(of: curve, steps: context.gait.steps, pass: pass.index))
        }

        let centimetersPerPixel = scale.metersPerPixel * 100
        var oscillations = StepAccumulator()
        for placed in context.validSteps {
            let step = placed.step
            guard let next = step.nextContralateralContact, next.time > step.initialContact.time,
                  let curve = curves[placed.pass.index],
                  let highest = curve.maximum(from: step.initialContact.time, to: next.time),
                  let lowest = curve.minimum(from: step.initialContact.time, to: next.time) else { continue }
            let frames = min(step.initialContact.frameIndex, next.frameIndex)...max(step.initialContact.frameIndex, next.frameIndex)
            guard let confidence = series.meanConfidence(of: Self.hips, frames: frames),
                  context.criticalConfidence(of: Self.hips, at: step.initialContact.frameIndex) != nil else { continue }
            oscillations.add((highest - lowest) * centimetersPerPixel, confidence: confidence)
        }
        guard oscillations.count > 0 else {
            let reasons = context.reasonsForNoSamples(nearSideOnly: false)
            return [.unavailable(.verticalOscillation, reasons: reasons), .unavailable(.verticalRatio, reasons: reasons)]
        }

        var oscillation = RawMeasurement(metric: .verticalOscillation)
        oscillation.samples = oscillations.samples
        oscillation.validStepCount = oscillations.count
        oscillation.keypointConfidence = oscillations.meanConfidence

        guard let stepLengthCm = context.stepLengthCm, stepLengthCm > 0 else {
            return [oscillation, .unavailable(.verticalRatio, reasons: [.speedUnknown], validStepCount: oscillations.count)]
        }
        var ratio = RawMeasurement(metric: .verticalRatio)
        ratio.samples = oscillations.samples.map { 100 * $0 / stepLengthCm }
        ratio.validStepCount = oscillations.count
        ratio.keypointConfidence = oscillations.meanConfidence
        ratio.dependencies = [.verticalOscillation, .stepLength]
        return [oscillation, ratio]
    }

    /// Hip-height drift in pixels per second: the median slope between successive contacts of the same foot
    /// (falling back to successive contacts of either foot). 0 when the pass has no such pair.
    static func driftSlope(of curve: SampledCurve, steps: [Step], pass: Int) -> Double {
        func slopes(_ next: (Step) -> GaitEvent?) -> [Double] {
            steps.compactMap { step in
                guard step.passIndex == pass, let later = next(step), later.time > step.initialContact.time,
                      let start = curve.value(at: step.initialContact.time), let end = curve.value(at: later.time) else { return nil }
                return (end - start) / (later.time - step.initialContact.time)
            }
        }
        return Stats.median(slopes(\.nextIpsilateralContact)) ?? Stats.median(slopes(\.nextContralateralContact)) ?? 0
    }
}
