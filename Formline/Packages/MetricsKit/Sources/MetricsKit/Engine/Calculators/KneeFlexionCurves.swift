import Core
import Foundation

/// The near-side knee flexion curve of every pass: `180° − ∠(hip, knee, ankle)`, 1-€-smoothed keypoints plus the
/// zero-phase low-pass. Shared by S4 (value at IC) and S5 (maximum over stance).
enum KneeFlexionCurves {
    static func build(_ context: MeasurementContext) -> [Int: SampledCurve] {
        let series = context.series
        return context.curves(lowPass: true) { pass, index in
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
