import Foundation

/// Result of `ChangePoint.hingeOnset`: the best fit of "flat, then a straight ramp".
///
/// `y = baseline` for `x < breakpoint`, `y = baseline + slope·(x − breakpoint)` for `x ≥ breakpoint`.
/// The three sums of squared errors let a caller decide whether the break is real: the hinge always fits at
/// least as well as a constant, so compare how much better it is with the noise it has to beat.
public struct HingeFit: Sendable, Equatable {
    /// Index into `x` of the knot sample: `breakpoint == x[breakIndex]`. Samples `0...breakIndex` lie on the flat
    /// part, samples after it on the ramp.
    public var breakIndex: Int
    /// τ, the `x` at which the ramp starts.
    public var breakpoint: Double
    /// a, the level before the break.
    public var baseline: Double
    /// b, change in `y` per unit `x` after the break (either sign).
    public var slope: Double
    /// Sum of squared errors of the hinge model at the chosen break.
    public var hingeSSE: Double
    /// Sum of squared errors of one straight line through all points (drift from the very start).
    public var lineSSE: Double
    /// Sum of squared errors around the mean (no drift at all).
    public var constantSSE: Double
    /// Number of samples the fit used.
    public var sampleCount: Int

    /// Memberwise initialiser (the fit itself comes from `ChangePoint.hingeOnset`).
    public init(breakIndex: Int, breakpoint: Double, baseline: Double, slope: Double,
                hingeSSE: Double, lineSSE: Double, constantSSE: Double, sampleCount: Int) {
        self.breakIndex = breakIndex
        self.breakpoint = breakpoint
        self.baseline = baseline
        self.slope = slope
        self.hingeSSE = hingeSSE
        self.lineSSE = lineSSE
        self.constantSSE = constantSSE
        self.sampleCount = sampleCount
    }

    /// Share of the variation around the mean that the hinge explains, `1 − hingeSSE / constantSSE` (0…1; an R²).
    /// 0 when the data are constant.
    public var varianceExplained: Double {
        constantSSE > 0 ? min(1, max(0, 1 - hingeSSE / constantSSE)) : 0
    }

    /// How much better the hinge fits than a single straight line, `1 − hingeSSE / lineSSE`. Near 0 (or negative)
    /// means the data drift from the start and no distinct onset is supported.
    public var improvementOverLine: Double {
        lineSSE > 0 ? 1 - hingeSSE / lineSSE : 0
    }

    /// Model value at `x`.
    public func value(at x: Double) -> Double {
        baseline + slope * max(0, x - breakpoint)
    }
}

extension ChangePoint {
    /// Finds where a flat series starts to drift: the breakpoint τ minimising the squared error of
    /// `y = a` for `x < τ`, `y = a + b·(x − τ)` for `x ≥ τ`.
    ///
    /// τ is searched over the observed `x` values (`τ = x[k]`); for each candidate `a` and `b` are the
    /// least-squares estimates, and the candidate with the smallest error wins (the earliest on ties).
    ///
    /// - Parameters:
    ///   - x: positions (time or distance), finite and sorted ascending.
    ///   - y: observations, same count as `x`.
    ///   - minSegment: minimum samples on the flat part (`breakIndex + 1`) AND on the ramp
    ///     (`count − 1 − breakIndex`). Values below 2 count as 2, because a one-point ramp fits anything.
    /// - Returns: `nil` when the counts differ, a value is non-finite, `x` is not ascending, there are fewer than
    ///   `2·minSegment` samples, no candidate has a ramp that leaves the knot (`x` equal to the knot's on every
    ///   later sample), or the values are so large that their squares overflow. Every number in a returned fit
    ///   is finite.
    public static func hingeOnset(x: [Double], y: [Double], minSegment: Int) -> HingeFit? {
        let minimum = max(2, minSegment)
        let count = x.count
        guard count == y.count, count / 2 >= minimum, let meanX = Stats.mean(x), let meanY = Stats.mean(y) else { return nil }
        for index in 1..<count where x[index] < x[index - 1] { return nil }

        // Suffix sums of the centred data: tail[k] covers samples k ..< count.
        var tailX = [Double](repeating: 0, count: count + 1)
        var tailXX = tailX
        var tailY = tailX
        var tailXY = tailX
        for index in stride(from: count - 1, through: 0, by: -1) {
            let cx = x[index] - meanX
            let cy = y[index] - meanY
            tailX[index] = tailX[index + 1] + cx
            tailXX[index] = tailXX[index + 1] + cx * cx
            tailY[index] = tailY[index + 1] + cy
            tailXY[index] = tailXY[index + 1] + cx * cy
        }
        var totalYY = 0.0
        for value in y { totalYY += (value - meanY) * (value - meanY) }
        let totalXX = tailXX[0]
        let totalXY = tailXY[0]
        let lineSSE = totalXX > 0 ? max(0, totalYY - totalXY * totalXY / totalXX) : totalYY
        guard totalYY.isFinite, totalXX.isFinite, totalXY.isFinite, lineSSE.isFinite else { return nil }

        let n = Double(count)
        var best: HingeFit?
        for knot in (minimum - 1)...(count - 1 - minimum) {
            let rampCount = Double(count - 1 - knot)
            let tau = x[knot] - meanX
            // h = max(0, x − τ): zero up to the knot, x − τ after it.
            let sumH = tailX[knot + 1] - rampCount * tau
            let sumHH = tailXX[knot + 1] - 2 * tau * tailX[knot + 1] + rampCount * tau * tau
            let sumHY = tailXY[knot + 1] - tau * tailY[knot + 1]
            let determinant = n * sumHH - sumH * sumH
            guard sumHH > 0, determinant > 1e-12 * n * sumHH else { continue }
            let slope = n * sumHY / determinant              // Σ(y − ȳ) = 0 removes the other term
            let centredBaseline = -slope * sumH / n
            let explained = slope * sumHY
            guard slope.isFinite, centredBaseline.isFinite, explained.isFinite else { continue }
            let sse = max(0, totalYY - explained)
            if sse < (best?.hingeSSE ?? .infinity) {
                best = HingeFit(breakIndex: knot, breakpoint: x[knot], baseline: centredBaseline + meanY, slope: slope,
                                hingeSSE: sse, lineSSE: lineSSE, constantSSE: totalYY, sampleCount: count)
            }
        }
        return best
    }
}
