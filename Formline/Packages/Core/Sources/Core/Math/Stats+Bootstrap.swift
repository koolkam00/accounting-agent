import Foundation

extension Stats {
    /// Percentile-method bootstrap confidence interval for any statistic of an i.i.d. sample (e.g. steps of a clip).
    ///
    /// Draws `resamples` samples of `values.count` values with replacement, evaluates `statistic` on each, and
    /// returns the central `level` interval of the replicates (type-7 quantiles at `(1 − level)/2` and
    /// `1 − (1 − level)/2`). Resampling uses only the generator's 64-bit stream, so a `SeededGenerator` gives the
    /// same interval on every platform.
    ///
    /// Returns `nil` — rather than a misleading interval — when `values` is empty or contains a non-finite value,
    /// `resamples < 1`, `level` is outside `(0, 1)`, or the statistic is undefined (`nil` / non-finite) on more
    /// than half of the resamples. Replicates where the statistic is undefined are dropped.
    ///
    /// The percentile interval is too narrow for small samples: for the mean of Gaussian data a nominal 95 %
    /// interval covers the truth about 93 % of the time at n = 30, 89 % at n = 10 and 84 % at n = 5 (simulation),
    /// and with a single value it has zero width. For the MEDIAN (what the per-step metrics report) it covers
    /// about 76 % at n = 3, 87 % at n = 4 and 92–95 % from n = 5 upwards. Callers decide the minimum sample size
    /// they will report; calling an interval over 3 or 4 steps "95 %" would overstate it.
    public static func bootstrapCI(_ values: [Double], statistic: ([Double]) -> Double?, resamples: Int = 1000, level: Double = 0.95,
                                   using generator: inout some RandomNumberGenerator) -> ValueInterval? {
        guard !values.isEmpty, allFinite(values), resamples >= 1, level > 0, level < 1 else { return nil }
        let count = values.count
        var replicates = [Double]()
        replicates.reserveCapacity(resamples)
        var resample = [Double](repeating: 0, count: count)
        for _ in 0..<resamples {
            for slot in 0..<count {
                resample[slot] = values[RandomSampling.uniformIndex(below: count, using: &generator)]
            }
            if let replicate = statistic(resample), replicate.isFinite {
                replicates.append(replicate)
            }
        }
        guard replicates.count * 2 >= resamples else { return nil }
        return percentileInterval(replicates, level: level)
    }

    /// Indices of one moving-block bootstrap resample of a series of `count` equally spaced observations
    /// (Künsch 1989). Use it to resample serially correlated data such as a Watch metric over a run, where the
    /// ordinary bootstrap would understate the uncertainty.
    ///
    /// `⌈count / L⌉` blocks of `L = blockLength` consecutive indices are drawn; each block start is uniform over
    /// the `count − L + 1` positions where a whole block fits (no wrap-around), the blocks are concatenated and
    /// the result is truncated to exactly `count` indices. Apply the same indices to every column of a design
    /// matrix so rows stay aligned.
    ///
    /// Edge cases: `count ≤ 0` → `[]`; `blockLength ≤ 1` → the ordinary i.i.d. bootstrap;
    /// `blockLength ≥ count` → the identity `0 ..< count` (one block: there is nothing to resample, so a caller
    /// that sees no spread should report no interval).
    /// - Parameter blockLength: block length in SAMPLES (convert from seconds with the series' sampling interval).
    public static func blockBootstrapIndices(count: Int, blockLength: Int, using generator: inout some RandomNumberGenerator) -> [Int] {
        guard count > 0 else { return [] }
        let length = min(max(1, blockLength), count)
        let startCount = count - length + 1
        var indices = [Int]()
        indices.reserveCapacity(count + length)
        while indices.count < count {
            let start = RandomSampling.uniformIndex(below: startCount, using: &generator)
            for offset in 0..<length where indices.count < count {
                indices.append(start + offset)
            }
        }
        return indices
    }
}
