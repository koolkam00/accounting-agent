import Foundation

/// Interpolation over tabulated values, e.g. the speed-aware reference bands of spec §4.
public enum Interpolation {
    /// Piecewise-linear interpolation through the knots `(xs[i], ys[i])`, **clamped at both ends**: below the
    /// first knot it returns `ys.first`, above the last knot `ys.last` — it never extrapolates. This is the rule
    /// the speed-aware reference bands use (spec §4: "linearly interpolated, clamped at the ends").
    ///
    /// `xs` must be sorted ascending. Repeated knots are allowed and make a step: exactly at a repeated `x` the
    /// value of the LAST of the repeated knots is returned.
    ///
    /// Returns `nil` when there are no knots, `xs` and `ys` differ in length, `xs` is not ascending, or `x` or any
    /// knot is non-finite.
    public static func piecewiseLinear(at x: Double, xs: [Double], ys: [Double]) -> Double? {
        guard let firstX = xs.first, let firstY = ys.first, let lastX = xs.last, let lastY = ys.last,
              xs.count == ys.count, x.isFinite,
              xs.allSatisfy(\.isFinite), ys.allSatisfy(\.isFinite) else { return nil }
        for index in 1..<xs.count where xs[index] < xs[index - 1] { return nil }
        if x < firstX { return firstY }
        if x >= lastX { return lastY }
        // Binary search for the first knot strictly greater than x. Because xs[0] ≤ x < xs[count − 1],
        // 1 ≤ upper ≤ count − 1 and xs[upper − 1] ≤ x < xs[upper], so the denominator below is never zero.
        var low = 0
        var high = xs.count
        while low < high {
            let middle = (low + high) / 2
            if xs[middle] <= x { low = middle + 1 } else { high = middle }
        }
        let upper = low
        let x0 = xs[upper - 1]
        let x1 = xs[upper]
        let t = (x - x0) / (x1 - x0)
        return ys[upper - 1] + t * (ys[upper] - ys[upper - 1])
    }
}
