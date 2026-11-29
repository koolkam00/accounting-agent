import XCTest
@testable import Core

/// Review tests for `Stats`: a second NumPy data set, brute-force definitions, exact enumeration of a small
/// bootstrap, and the guarantee that finite input never produces NaN or ±∞.
///
///     q = np.array([((37*m) % 101)/7.0 - 3 for m in range(23)])
///     np.quantile(q, p)   np.std(q, ddof=1)   np.median(np.abs(q - np.median(q)))        # NumPy 2.5.5
final class StatsIndependentTests: XCTestCase {
    private let sample: [Double] = (0..<23).map { (m: Int) -> Double in
        let residue: Int = (37 * m) % 101
        return Double(residue) / 7.0 - 3.0
    }

    func testMatchesNumpyOnASecondDataSet() throws {
        let expected: [(Double, Double)] = [(0.05, -2.528571428571429), (0.25, 0.0714285714285714), (0.5, 3.7142857142857144),
                                            (0.62, 5.417142857142857), (0.975, 10.621428571428572)]
        for (q, value) in expected { XCTAssertEqual(try XCTUnwrap(Stats.quantile(sample, q)), value, accuracy: 1e-12, "q = \(q)") }
        XCTAssertEqual(try XCTUnwrap(Stats.iqr(sample)), 7.214285714285714, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(Stats.standardDeviation(sample)), 4.393010353885752, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(Stats.mad(sample)), 3.8571428571428568, accuracy: 1e-12)
    }

    // MARK: - Definitions, by brute force

    /// Type 7 by its geometric definition: plot the sorted values at the plotting positions `k/(n − 1)`, join the
    /// dots, read the curve at `q`. A linear scan over the segments — no index arithmetic shared with `Stats`.
    private func quantileByPlottingPositions(_ values: [Double], _ q: Double) -> Double {
        let sorted = values.sorted()
        guard sorted.count > 1 else { return sorted[0] }
        let last = Double(sorted.count - 1)
        for k in 1..<sorted.count where q <= Double(k) / last {
            let left = Double(k - 1) / last
            let right = Double(k) / last
            return sorted[k - 1] + (sorted[k] - sorted[k - 1]) * (q - left) / (right - left)
        }
        return sorted[sorted.count - 1]
    }

    func testQuantileMedianIqrAndMadAgreeWithTheirDefinitions() throws {
        var generator = SeededGenerator(seed: 909)
        for count in 1...40 {
            // Rounded to one decimal so that ties are common.
            let values = (0..<count).map { _ in (generator.nextGaussian(mean: 20, standardDeviation: 3) * 10).rounded() / 10 }
            let sorted = values.sorted()
            for q in stride(from: 0.0, through: 1.0, by: 0.0625) {
                let value = try XCTUnwrap(Stats.quantile(values, q))
                XCTAssertEqual(value, quantileByPlottingPositions(values, q), accuracy: 1e-11, "n = \(count), q = \(q)")
                XCTAssertTrue(value >= sorted[0] && value <= sorted[count - 1])
            }
            // Median: half the values on each side.
            let median = try XCTUnwrap(Stats.median(values))
            XCTAssertGreaterThanOrEqual(values.filter { $0 <= median }.count * 2, count)
            XCTAssertGreaterThanOrEqual(values.filter { $0 >= median }.count * 2, count)
            XCTAssertEqual(median, try XCTUnwrap(Selection.median(ofFinite: values)), accuracy: 1e-12)
            // MAD: the median of the distances to the median, recomputed with the brute-force quantile.
            let distances = values.map { abs($0 - quantileByPlottingPositions(values, 0.5)) }
            XCTAssertEqual(try XCTUnwrap(Stats.mad(values)), quantileByPlottingPositions(distances, 0.5), accuracy: 1e-11)
            XCTAssertEqual(try XCTUnwrap(Stats.iqr(values)),
                           quantileByPlottingPositions(values, 0.75) - quantileByPlottingPositions(values, 0.25), accuracy: 1e-11)
        }
    }

    func testVarianceMatchesThePairwiseDefinition() throws {
        // Var = Σᵢ<ⱼ (xᵢ − xⱼ)² / (n·(n − 1)): no mean involved at all.
        var generator = SeededGenerator(seed: 910)
        for count in [2, 3, 10, 57] {
            let values = (0..<count).map { _ in generator.nextGaussian(mean: -40, standardDeviation: 9) }
            var pairSum = 0.0
            for i in 0..<count { for j in (i + 1)..<count { pairSum += (values[i] - values[j]) * (values[i] - values[j]) } }
            let expected = pairSum / Double(count * (count - 1))
            XCTAssertEqual(try XCTUnwrap(Stats.variance(values)), expected, accuracy: 1e-10 * expected)
            XCTAssertEqual(try XCTUnwrap(Stats.standardDeviation(values)), expected.squareRoot(), accuracy: 1e-10 * expected)
            let mean = try XCTUnwrap(Stats.mean(values))
            XCTAssertEqual(try XCTUnwrap(Stats.coefficientOfVariation(values)), expected.squareRoot() / abs(mean), accuracy: 1e-12)
        }
    }

    // MARK: - Invariants

    func testOrderStatisticsAreEquivariantAndMonotone() throws {
        var generator = SeededGenerator(seed: 911)
        let values = (0..<37).map { _ in generator.nextGaussian(mean: 5, standardDeviation: 2) }
        var previous = -Double.infinity
        for q in stride(from: 0.0, through: 1.0, by: 0.05) {
            let value = try XCTUnwrap(Stats.quantile(values, q))
            XCTAssertGreaterThanOrEqual(value, previous, "quantiles never decrease in q")
            previous = value
            // x → a·x + b with a > 0 maps the q-quantile to a·Q + b; with a < 0 it maps to the (1 − q)-quantile.
            XCTAssertEqual(try XCTUnwrap(Stats.quantile(values.map { 3 * $0 - 7 }, q)), 3 * value - 7, accuracy: 1e-11)
            XCTAssertEqual(try XCTUnwrap(Stats.quantile(values.map { -2 * $0 + 1 }, 1 - q)), -2 * value + 1, accuracy: 1e-11)
        }
        // Spread statistics ignore shifts and scale with |a|.
        let moved = values.map { -2.5 * $0 + 1000 }
        XCTAssertEqual(try XCTUnwrap(Stats.iqr(moved)), 2.5 * (try XCTUnwrap(Stats.iqr(values))), accuracy: 1e-10)
        XCTAssertEqual(try XCTUnwrap(Stats.mad(moved)), 2.5 * (try XCTUnwrap(Stats.mad(values))), accuracy: 1e-10)
        XCTAssertEqual(try XCTUnwrap(Stats.standardDeviation(moved)), 2.5 * (try XCTUnwrap(Stats.standardDeviation(values))), accuracy: 1e-10)
        // For Gaussian data the three robust-to-classical conversions agree: SD ≈ 1.4826·MAD ≈ IQR/1.349.
        let large = (0..<20_000).map { _ in generator.nextGaussian(mean: 0, standardDeviation: 4) }
        XCTAssertEqual(Stats.madToSigma * (try XCTUnwrap(Stats.mad(large))), 4, accuracy: 0.12)
        XCTAssertEqual(try XCTUnwrap(Stats.iqr(large)) / 1.3489795, 4, accuracy: 0.12)
        // The personal-baseline rule (§4.1): median ± 1.5 × IQR of six sessions, by hand.
        let sessions = [171.0, 174, 169, 172, 176, 173]              // sorted: 169 171 172 173 174 176
        XCTAssertEqual(Stats.median(sessions), 172.5)
        XCTAssertEqual(try XCTUnwrap(Stats.iqr(sessions)), 173.75 - 171.25, accuracy: 1e-12)   // h = 1.25 and 3.75
    }

    // MARK: - Finite in, finite or nil out

    /// The documented promise is that callers never receive NaN or ±∞. Values near the top of the Double range
    /// used to break it: `quantile([−1e308, 1e308], 0)` was NaN and their median was +∞.
    func testFiniteInputNeverProducesNaNOrInfinity() {
        let extreme: [[Double]] = [
            [-1e308, 1e308], [1e308, 1e308], [-1e308, -1e308, 1e308], [1.7e308, -1.7e308, 1.7e308, 0], [1e308, 1e308, 1e308, 1e308, -1e308],
            [Double.greatestFiniteMagnitude, -Double.greatestFiniteMagnitude], [1e200, -1e200, 3], [Double.leastNonzeroMagnitude, 1, -1],
            [Double.leastNonzeroMagnitude, 0], [0, 0, 0],
            [Double.leastNonzeroMagnitude, -Double.leastNonzeroMagnitude, 2048 * Double.leastNonzeroMagnitude],
        ]
        for values in extreme {
            var results: [Double?] = [Stats.mean(values), Stats.median(values), Stats.iqr(values), Stats.variance(values),
                                      Stats.standardDeviation(values), Stats.coefficientOfVariation(values), Stats.mad(values)]
            for q in [0, 0.1, 0.25, 0.5, 0.9, 1] { results.append(Stats.quantile(values, q)) }
            if let interval = Stats.percentileInterval(values, level: 0.95) { results += [interval.lower, interval.upper] }
            for result in results {
                if let result { XCTAssertTrue(result.isFinite, "\(result) from \(values)") }
            }
            // Location statistics always exist for finite input and stay inside the data.
            let low = values.min() ?? 0
            let high = values.max() ?? 0
            for location in [Stats.mean(values), Stats.median(values), Stats.quantile(values, 0), Stats.quantile(values, 0.3), Stats.quantile(values, 1)] {
                XCTAssertNotNil(location, "\(values)")
                if let location { XCTAssertTrue(location >= low && location <= high, "\(location) outside \(values)") }
            }
        }
        XCTAssertEqual(Stats.quantile([-1e308, 1e308], 0), -1e308)
        XCTAssertEqual(Stats.quantile([-1e308, 1e308], 1), 1e308)
        XCTAssertEqual(Stats.median([-1e308, 1e308]), 0)
        XCTAssertEqual(Stats.mean([1e308, 1e308]), 1e308)
        XCTAssertNil(Stats.iqr([-1e308, 1e308, -1e308, 1e308]), "a spread of 2e308 does not fit in a Double")
        XCTAssertNil(Stats.standardDeviation([1e200, -1e200]))
    }

    // MARK: - Bootstrap, exactly

    /// For the sample {0, 1, 5} the bootstrap distribution of the mean can be written out: 27 equally likely
    /// resamples, sums 0·1 1·3 2·3 3·1 5·3 6·6 7·3 10·3 11·3 15·1 (value·ways). Its cumulative probabilities
    /// 1/27, 4/27, … put the 2.5 % and 10 % points at sums 0 and 1, the 90 % and 97.5 % points at sums 11 and 15.
    /// With 6000 resamples the percentile interval must land exactly on those atoms.
    func testBootstrapIntervalMatchesTheFullyEnumeratedDistribution() throws {
        let sample = [0.0, 1, 5]
        var sums = [Double]()
        for a in sample { for b in sample { for c in sample { sums.append(a + b + c) } } }
        sums.sort()
        func atom(cumulativeProbability p: Double) -> Double { sums[Int((p * 27).rounded(.up)) - 1] / 3 }
        XCTAssertEqual([atom(cumulativeProbability: 0.025), atom(cumulativeProbability: 0.1), atom(cumulativeProbability: 0.9), atom(cumulativeProbability: 0.975)],
                       [0, 1.0 / 3, 11.0 / 3, 5])
        for seed in [1, 2, 3] as [UInt64] {
            var generator = SeededGenerator(seed: seed)
            let wide = try XCTUnwrap(Stats.bootstrapCI(sample, statistic: Stats.mean, resamples: 6000, level: 0.95, using: &generator))
            XCTAssertEqual(wide.lower, 0, accuracy: 1e-12, "seed \(seed)")
            XCTAssertEqual(wide.upper, 5, accuracy: 1e-12, "seed \(seed)")
            let narrow = try XCTUnwrap(Stats.bootstrapCI(sample, statistic: Stats.mean, resamples: 6000, level: 0.8, using: &generator))
            XCTAssertEqual(narrow.lower, 1.0 / 3, accuracy: 1e-12, "seed \(seed)")
            XCTAssertEqual(narrow.upper, 11.0 / 3, accuracy: 1e-12, "seed \(seed)")
        }
        // The replicate frequencies themselves follow the enumeration: P(mean = 2) = 6/27.
        var generator = SeededGenerator(seed: 4)
        var hits = 0
        var total = 0
        _ = Stats.bootstrapCI(sample, statistic: { resample in
            total += 1
            if resample.reduce(0, +) == 6 { hits += 1 }
            return Stats.mean(resample)
        }, resamples: 9000, level: 0.95, using: &generator)
        XCTAssertEqual(total, 9000, "the statistic is evaluated once per resample")
        XCTAssertEqual(Double(hits) / 9000, 6.0 / 27, accuracy: 0.02)        // binomial SD 0.0044
    }

    /// The documented small-sample behaviour of the percentile interval for the MEDIAN of a handful of steps:
    /// close to nominal from 5 values, clearly short of it at 3 (simulation: 76 %, 87 %, 94 % for n = 3, 4, 5).
    /// 500 seeded Gaussian samples per size, 300 resamples each; binomial SE ≈ 2 points at n = 3, 1 point at n = 5.
    func testMedianIntervalCoverageForAHandfulOfSteps() throws {
        var generator = SeededGenerator(seed: 95)
        var coverage = [Int: Double]()
        for count in [3, 4, 5, 8] {
            var covered = 0
            for _ in 0..<500 {
                let steps = (0..<count).map { _ in generator.nextGaussian(mean: 18, standardDeviation: 2.5) }
                let interval = try XCTUnwrap(Stats.bootstrapCI(steps, statistic: Stats.median, resamples: 300, level: 0.95, using: &generator))
                if interval.contains(18) { covered += 1 }
            }
            coverage[count] = Double(covered) / 500
        }
        XCTAssertEqual(coverage[3] ?? .nan, 0.76, accuracy: 0.08, "a '95 %' interval over 3 steps covers about three times in four")
        XCTAssertEqual(coverage[4] ?? .nan, 0.87, accuracy: 0.07)
        XCTAssertGreaterThanOrEqual(coverage[5] ?? .nan, 0.89)
        XCTAssertGreaterThanOrEqual(coverage[8] ?? .nan, 0.87)
        XCTAssertLessThan(coverage[3] ?? .nan, coverage[5] ?? .nan)
    }

    /// Moving blocks without wrap-around visit the ends of a series less often than the middle. The exact expected
    /// number of times each index appears is computed by enumerating every combination of block starts.
    func testBlockBootstrapIndexFrequenciesMatchExhaustiveEnumeration() {
        let count = 12
        let blockLength = 5                       // 3 blocks (the last truncated to 2), 8 admissible starts
        let starts = count - blockLength + 1
        var expected = [Double](repeating: 0, count: count)
        for first in 0..<starts {
            for second in 0..<starts {
                for third in 0..<starts {
                    let indices = (0..<5).map { first + $0 } + (0..<5).map { second + $0 } + (0..<2).map { third + $0 }
                    for index in indices { expected[index] += 1 }
                }
            }
        }
        expected = expected.map { $0 / Double(starts * starts * starts) }
        XCTAssertEqual(expected.reduce(0, +), Double(count), accuracy: 1e-12)
        XCTAssertLessThan(expected[0], expected[5], "edges are under-represented")
        var generator = SeededGenerator(seed: 12)
        let repetitions = 40_000
        var observed = [Double](repeating: 0, count: count)
        for _ in 0..<repetitions {
            let indices = Stats.blockBootstrapIndices(count: count, blockLength: blockLength, using: &generator)
            XCTAssertEqual(indices.count, count)
            for index in indices { observed[index] += 1 }
        }
        for index in 0..<count {
            // Per-resample count has SD < 1, so the mean of 40 000 has SE < 0.005.
            XCTAssertEqual(observed[index] / Double(repetitions), expected[index], accuracy: 0.025, "index \(index)")
        }
    }
}
