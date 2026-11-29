import Foundation

/// Change-point detection for series such as the pace-adjusted residuals of a race (spec §4.5 race report).
public enum ChangePoint {
    /// Binary segmentation for shifts in the mean (Scott & Knott 1974; Vostrikova 1981).
    ///
    /// A segment's cost is its sum of squared deviations from its own mean. The best split of the whole series is
    /// the one that lowers the total cost most; it is accepted when that reduction
    /// `gain = n_L·n_R/(n_L + n_R) · (mean_L − mean_R)²` is **strictly greater than `penalty`**, and the two halves
    /// are then searched in the same way.
    ///
    /// - Parameters:
    ///   - minSegment: minimum number of samples on each side of any change point (values < 1 count as 1).
    ///   - penalty: required cost reduction per change point, in squared units of `x`. `suggestedMeanShiftPenalty`
    ///     gives a data-driven default; a larger penalty finds fewer change points.
    /// - Returns: change points in ascending order. Each is the index of the FIRST sample of a new segment, so a
    ///   result `[k]` means `x[..<k]` and `x[k...]` have different means. Empty when nothing clears the penalty,
    ///   the series is shorter than `2·minSegment`, or `x`/`penalty` contain a non-finite value.
    public static func binarySegmentationMeanShift(_ x: [Double], minSegment: Int, penalty: Double) -> [Int] {
        let minimum = max(1, minSegment)
        guard x.count / 2 >= minimum, penalty.isFinite, let mean = Stats.mean(x) else { return [] }
        // Prefix sums of the centred series: segment sums in O(1) with little cancellation.
        var prefix = [Double](repeating: 0, count: x.count + 1)
        var totalSumOfSquares = 0.0
        for index in x.indices {
            let centred = x[index] - mean
            prefix[index + 1] = prefix[index] + centred
            totalSumOfSquares += centred * centred
        }
        // A gain below this is rounding noise (e.g. a constant series), never a change point.
        let roundingFloor = 1e-12 * totalSumOfSquares

        var changePoints = [Int]()
        var pending = [(start: 0, end: x.count)]
        while let segment = pending.popLast() {
            let length = segment.end - segment.start
            guard length >= 2 * minimum else { continue }
            let total = prefix[segment.end] - prefix[segment.start]
            let baseline = total * total / Double(length)
            var bestGain = -Double.infinity
            var bestSplit = segment.start
            for split in (segment.start + minimum)...(segment.end - minimum) {
                let left = prefix[split] - prefix[segment.start]
                let right = total - left
                let gain = left * left / Double(split - segment.start) + right * right / Double(segment.end - split) - baseline
                if gain > bestGain {
                    bestGain = gain
                    bestSplit = split
                }
            }
            guard bestGain > max(roundingFloor, penalty) else { continue }
            changePoints.append(bestSplit)
            pending.append((segment.start, bestSplit))
            pending.append((bestSplit, segment.end))
        }
        return changePoints.sorted()
    }

    /// A data-driven penalty for `binarySegmentationMeanShift`: `3·σ̂²·ln(n)`.
    ///
    /// `σ̂` is the noise standard deviation estimated robustly from first differences,
    /// `1.4826 · MAD(xᵢ₊₁ − xᵢ) / √2`, which is insensitive to the level shifts being looked for.
    /// The factor 3 is deliberately stricter than the BIC value 2. In Monte Carlo runs on pure Gaussian noise
    /// (n = 200, `minSegment` 10) the BIC penalty `2·σ̂²·ln(n)` reports a change point in about 4 % of series, this
    /// one in about 0.3–0.5 % — and a change point that is not there is worse than a missed one. The price is
    /// sensitivity: a shift must exceed about `σ·√(3·ln(n)·n / (n_L·n_R))` to be found.
    ///
    /// **Quantised or noise-free series.** When more than half of the first differences are identical (a
    /// noise-free step, or values rounded so coarsely that neighbours are usually equal) the MAD is exactly 0 and
    /// says nothing about the noise. `σ̂` then falls back to the plain standard deviation of the differences
    /// `÷ √2`, so the penalty does not collapse to 0 and let every small blip through. The Gaussian calibration
    /// above does not hold for such data; pass your own penalty if it matters.
    ///
    /// `nil` — no honest noise estimate — for fewer than 3 samples, non-finite input, values so large that the
    /// estimate overflows, and a series whose first differences are ALL equal (a constant or an exact straight
    /// line), where both estimates are 0 and a zero penalty would accept any split.
    public static func suggestedMeanShiftPenalty(for x: [Double]) -> Double? {
        guard x.count >= 3, Stats.allFinite(x) else { return nil }
        var differences = [Double]()
        differences.reserveCapacity(x.count - 1)
        for index in 1..<x.count { differences.append(x[index] - x[index - 1]) }
        guard let spread = Stats.mad(differences) else { return nil }
        var sigma = Stats.madToSigma * spread / 2.0.squareRoot()
        if sigma == 0 {
            guard let deviation = Stats.standardDeviation(differences) else { return nil }
            sigma = deviation / 2.0.squareRoot()
        }
        let penalty = 3 * sigma * sigma * log(Double(x.count))
        return penalty.isFinite && penalty > 0 ? penalty : nil
    }
}
