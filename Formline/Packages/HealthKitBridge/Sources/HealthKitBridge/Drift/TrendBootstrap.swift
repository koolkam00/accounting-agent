import Core
import Foundation

/// Block-bootstrap interval for one coefficient of a robust (Huber) fit, and the seed that makes it repeatable.
enum TrendBootstrap {
    /// Percentile interval of the coefficient over moving-block resamples of the observations.
    ///
    /// Whole rows (value, speed, grade, time) are resampled in blocks of `blockLength` consecutive rows
    /// (`Stats.blockBootstrapIndices`), so the serial correlation of a Watch metric inside a block is kept and
    /// the interval is not too narrow, as it would be if the samples were treated as independent.
    ///
    /// `nil` — no interval rather than a misleading one — when `resamples < 1`, there is only one block,
    /// more than half of the refits fail, or the replicates do not spread at all.
    static func interval(x: [[Double]], y: [Double], coefficient: Int, blockLength: Int, resamples: Int, level: Double,
                         delta: Double, seed: UInt64) -> ValueInterval? {
        let count = y.count
        guard resamples >= 1, count == x.count, blockLength >= 1, count > blockLength else { return nil }
        var generator = SeededGenerator(seed: seed)
        var replicates: [Double] = []
        replicates.reserveCapacity(resamples)
        var resampledX = x
        var resampledY = y
        for _ in 0..<resamples {
            let indices = Stats.blockBootstrapIndices(count: count, blockLength: blockLength, using: &generator)
            for (slot, index) in indices.enumerated() {
                resampledX[slot] = x[index]
                resampledY[slot] = y[index]
            }
            guard let fit = Regression.huber(x: resampledX, y: resampledY, delta: delta), coefficient < fit.coefficients.count else { continue }
            let value = fit.coefficients[coefficient]
            if value.isFinite { replicates.append(value) }
        }
        guard replicates.count * 2 >= resamples, let interval = Stats.percentileInterval(replicates, level: level),
              interval.width > 0 else { return nil }
        return interval
    }

    /// Rows per block for blocks of `blockSeconds`, given the rows' median spacing.
    static func blockLength(blockSeconds: TimeInterval, medianSpacing: TimeInterval?) -> Int {
        guard let medianSpacing, medianSpacing > 0, blockSeconds > 0 else { return 1 }
        return max(1, Int((blockSeconds / medianSpacing).rounded()))
    }

    /// A stable 64-bit seed from the workout, the metric, a purpose tag and the configured seed (FNV-1a).
    /// `Hasher` is not used: it is seeded per process, and the same workout must always give the same interval.
    static func seed(workoutID: UUID, metric: MetricID, purpose: UInt8, base: UInt64) -> UInt64 {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        func mix(_ byte: UInt8) {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01B3
        }
        withUnsafeBytes(of: workoutID.uuid) { bytes in
            for byte in bytes { mix(byte) }
        }
        for byte in metric.rawValue.utf8 { mix(byte) }
        mix(purpose)
        for shift in stride(from: 0, to: 64, by: 8) { mix(UInt8(truncatingIfNeeded: base >> UInt64(shift))) }
        return hash
    }
}
