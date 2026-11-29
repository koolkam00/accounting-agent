import Foundation

/// Offline (whole-series) filters and derivatives for uniformly sampled signals. Every function returns an array
/// with exactly the input's count, so results stay aligned with `PoseTrack.frames`.
public enum SignalProcessing {
    /// First derivative by finite differences, like `numpy.gradient`: the second-order central difference
    /// `(x[i+1] − x[i−1]) / (2·dt)` in the interior and first-order one-sided differences at the two ends.
    ///
    /// Exact for straight lines everywhere and for quadratics in the interior. It amplifies noise; for noisy
    /// keypoints prefer `savitzkyGolay(_:window:polynomialOrder:derivative:sampleSpacing:)` with `derivative: 1`.
    ///
    /// Fewer than two samples, or a `dt` that is not a positive finite number, gives zeros (same count as `x`).
    public static func centralDifference(_ x: [Double], dt: Double) -> [Double] {
        var result = [Double](repeating: 0, count: x.count)
        guard x.count >= 2, dt.isFinite, dt > 0 else { return result }
        let last = x.count - 1
        result[0] = (x[1] - x[0]) / dt
        result[last] = (x[last] - x[last - 1]) / dt
        if x.count > 2 {
            for index in 1..<last {
                result[index] = (x[index + 1] - x[index - 1]) / (2 * dt)
            }
        }
        return result
    }
}
