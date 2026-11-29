import Core
import Foundation

/// The near-side knee flexion curve of every pass: `180° − ∠(hip, knee, ankle)` from the 1-€-smoothed keypoints.
/// Shared by S4 (value at IC, event window) and S5 (maximum over stance, zero-phase low-pass).
enum KneeFlexionCurves {
    static func build(_ context: MeasurementContext, smoothing: CurveSmoothing) -> [Int: SampledCurve] {
        let series = context.series
        return context.curves(smoothing: smoothing) { pass, index in
            guard let side = pass.nearSide,
                  let hip = series.position(.hip(side), at: index),
                  let knee = series.position(.knee(side), at: index),
                  let ankle = series.position(.ankle(side), at: index) else { return nil }
            return Angles.flexion(hip, vertex: knee, ankle)
        }
    }

    static func joints(_ side: BodySide) -> [JointName] {
        [.hip(side), .knee(side), .ankle(side)]
    }
}
