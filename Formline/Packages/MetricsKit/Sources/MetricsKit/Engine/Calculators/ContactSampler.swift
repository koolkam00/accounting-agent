import Core
import Foundation

/// Reads a per-pass curve at the initial contact of every valid near-side step — the shape S2, S3, S4 and S9
/// share ("… at IC. Median of near-side steps").
enum ContactSampler {
    /// - Parameters:
    ///   - curves: one curve per pass index (`MeasurementContext.curves`).
    ///   - joints: the joints the quantity is computed from, for the step's side; their confidence in the contact
    ///     frame is term (a), and a step whose joints fall below the critical-frame floor is skipped.
    ///   - transform: applied to each sampled value (unit conversion, baseline subtraction); `nil` skips the step.
    static func sample(_ context: MeasurementContext, curves: [Int: SampledCurve], joints: (BodySide) -> [JointName],
                       transform: (Double, Step) -> Double? = { value, _ in value }) -> StepAccumulator {
        var accumulator = StepAccumulator()
        for placed in context.nearSideSteps {
            let step = placed.step
            guard let confidence = context.criticalConfidence(of: joints(step.side), at: step.initialContact.frameIndex),
                  let raw = curves[placed.pass.index]?.value(at: step.initialContact.time),
                  let value = transform(raw, step) else { continue }
            accumulator.add(value, confidence: confidence)
        }
        return accumulator
    }
}
