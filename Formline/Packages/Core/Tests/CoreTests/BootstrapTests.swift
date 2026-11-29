import XCTest
@testable import Core

final class BootstrapTests: XCTestCase {
    private func gaussianSample(count: Int, mean: Double, deviation: Double, using generator: inout SeededGenerator) -> [Double] {
        (0..<count).map { _ in generator.nextGaussian(mean: mean, standardDeviation: deviation) }
    }

    // MARK: - bootstrapCI

    /// The bootstrap CI of the mean of a known sample covers the true mean at roughly the nominal rate.
    /// 300 independent seeded samples (n = 30, true mean 10, SD 2), 400 resamples each, nominal 95 %.
    /// The percentile interval is known to under-cover slightly at this n (≈ 93–94 %); with 300 trials the
    /// binomial standard error is ≈ 1.4 points, so the accepted range is 89 %…98.5 %.
    func testMeanIntervalCoversTrueMeanAtRoughlyNominalRate() throws {
        var generator = SeededGenerator(seed: 20_261_129)
        let trials = 300
        var covered = 0
        var totalWidth = 0.0
        for _ in 0..<trials {
            let sample = gaussianSample(count: 30, mean: 10, deviation: 2, using: &generator)
            let interval = try XCTUnwrap(Stats.bootstrapCI(sample, statistic: Stats.mean, resamples: 400, level: 0.95, using: &generator))
            if interval.contains(10) { covered += 1 }
            totalWidth += interval.width
        }
        let coverage = Double(covered) / Double(trials)
        XCTAssertGreaterThanOrEqual(coverage, 0.89, "coverage \(coverage)")
        XCTAssertLessThanOrEqual(coverage, 0.985, "coverage \(coverage)")
        // Theory: width ≈ 2 · 1.96 · σ/√n = 1.43.
        XCTAssertEqual(totalWidth / Double(trials), 1.43, accuracy: 0.15)
    }

    func testLowerLevelGivesLowerCoverageAndNarrowerInterval() throws {
        var generator = SeededGenerator(seed: 5)
        let trials = 200
        var covered = 0
        for _ in 0..<trials {
            let sample = gaussianSample(count: 40, mean: 0, deviation: 1, using: &generator)
            let wide = try XCTUnwrap(Stats.bootstrapCI(sample, statistic: Stats.mean, resamples: 300, level: 0.95, using: &generator))
            let narrow = try XCTUnwrap(Stats.bootstrapCI(sample, statistic: Stats.mean, resamples: 300, level: 0.5, using: &generator))
            XCTAssertLessThan(narrow.width, wide.width)
            if narrow.contains(0) { covered += 1 }
        }
        // Nominal 50 %; binomial SE ≈ 3.5 points.
        XCTAssertEqual(Double(covered) / Double(trials), 0.5, accuracy: 0.13)
    }

    func testSameSeedGivesSameIntervalAndDifferentSeedDoesNot() throws {
        let sample = [45.41, 53.22, 52.15, 62.9, 43.25, 36.96, 46.78, 50.84, 49.93, 46.6]
        var first = SeededGenerator(seed: 1)
        var second = SeededGenerator(seed: 1)
        var third = SeededGenerator(seed: 2)
        let a = try XCTUnwrap(Stats.bootstrapCI(sample, statistic: Stats.median, resamples: 500, level: 0.95, using: &first))
        let b = try XCTUnwrap(Stats.bootstrapCI(sample, statistic: Stats.median, resamples: 500, level: 0.95, using: &second))
        let c = try XCTUnwrap(Stats.bootstrapCI(sample, statistic: Stats.mean, resamples: 500, level: 0.95, using: &third))
        XCTAssertEqual(a, b)
        XCTAssertNotEqual(a, c)
    }

    func testIntervalBracketsTheSampleStatisticAndStaysWithinTheData() throws {
        var generator = SeededGenerator(seed: 9)
        let sample = gaussianSample(count: 25, mean: 170, deviation: 6, using: &generator)
        let interval = try XCTUnwrap(Stats.bootstrapCI(sample, statistic: Stats.median, using: &generator))   // defaults: 1000 resamples, 95 %
        XCTAssertTrue(interval.contains(try XCTUnwrap(Stats.median(sample))))
        XCTAssertGreaterThanOrEqual(interval.lower, try XCTUnwrap(sample.min()))
        XCTAssertLessThanOrEqual(interval.upper, try XCTUnwrap(sample.max()))
        XCTAssertGreaterThan(interval.width, 0)
    }

    func testIntervalShrinksWithSampleSizeRoughlyAsOneOverRootN() throws {
        var generator = SeededGenerator(seed: 31)
        let small = gaussianSample(count: 25, mean: 0, deviation: 1, using: &generator)
        let large = gaussianSample(count: 400, mean: 0, deviation: 1, using: &generator)
        let smallCI = try XCTUnwrap(Stats.bootstrapCI(small, statistic: Stats.mean, resamples: 800, level: 0.95, using: &generator))
        let largeCI = try XCTUnwrap(Stats.bootstrapCI(large, statistic: Stats.mean, resamples: 800, level: 0.95, using: &generator))
        // √(400/25) = 4; allow sampling variation in both SD estimates.
        XCTAssertEqual(smallCI.width / largeCI.width, 4, accuracy: 1.5)
    }

    func testSingleValueGivesZeroWidthInterval() throws {
        var generator = SeededGenerator(seed: 1)
        let interval = try XCTUnwrap(Stats.bootstrapCI([3.5], statistic: Stats.mean, resamples: 50, level: 0.95, using: &generator))
        XCTAssertEqual(interval, ValueInterval(lower: 3.5, upper: 3.5))
    }

    func testInvalidRequestsGiveNil() {
        var generator = SeededGenerator(seed: 1)
        let sample = [1.0, 2, 3, 4]
        XCTAssertNil(Stats.bootstrapCI([], statistic: Stats.mean, resamples: 100, level: 0.95, using: &generator))
        XCTAssertNil(Stats.bootstrapCI(sample, statistic: Stats.mean, resamples: 0, level: 0.95, using: &generator))
        XCTAssertNil(Stats.bootstrapCI(sample, statistic: Stats.mean, resamples: 100, level: 0, using: &generator))
        XCTAssertNil(Stats.bootstrapCI(sample, statistic: Stats.mean, resamples: 100, level: 1, using: &generator))
        XCTAssertNil(Stats.bootstrapCI([1, .nan], statistic: Stats.mean, resamples: 100, level: 0.95, using: &generator))
    }

    func testStatisticThatIsMostlyUndefinedGivesNilButOccasionalNilIsTolerated() throws {
        var generator = SeededGenerator(seed: 12)
        let sample = [1.0, 2, 3, 4, 5, 6]
        XCTAssertNil(Stats.bootstrapCI(sample, statistic: { _ in nil }, resamples: 100, level: 0.95, using: &generator))
        XCTAssertNil(Stats.bootstrapCI(sample, statistic: { _ in Double.nan }, resamples: 100, level: 0.95, using: &generator))
        // Undefined only when the resample happens to contain no 6 (probability (5/6)⁶ ≈ 33 %): still reported.
        let sometimes = Stats.bootstrapCI(sample, statistic: { $0.contains(6) ? Stats.mean($0) : nil }, resamples: 400, level: 0.95, using: &generator)
        XCTAssertNotNil(sometimes)
        // Undefined unless the resample contains a 6 at least twice (≈ 26 % defined): refused.
        let rarely = Stats.bootstrapCI(sample, statistic: { $0.filter { $0 == 6 }.count >= 2 ? 1 : nil }, resamples: 400, level: 0.95, using: &generator)
        XCTAssertNil(rarely)
    }

    // MARK: - blockBootstrapIndices

    func testBlockIndicesKeepCountRangeAndRunsOfConsecutiveSamples() {
        var generator = SeededGenerator(seed: 21)
        let count = 103
        let blockLength = 10
        let indices = Stats.blockBootstrapIndices(count: count, blockLength: blockLength, using: &generator)
        XCTAssertEqual(indices.count, count)
        XCTAssertTrue(indices.allSatisfy { (0..<count).contains($0) })
        for blockStart in stride(from: 0, to: count, by: blockLength) {
            let block = Array(indices[blockStart..<min(blockStart + blockLength, count)])
            for offset in 1..<block.count {
                XCTAssertEqual(block[offset], block[0] + offset, "block at \(blockStart) must be consecutive")
            }
            XCTAssertLessThanOrEqual(block[0], count - blockLength, "a block never wraps past the end")
        }
    }

    func testBlockStartsAreUniformOverAllowedPositions() {
        var generator = SeededGenerator(seed: 22)
        let count = 20
        let blockLength = 5          // 16 allowed starts
        var starts = [Int](repeating: 0, count: count - blockLength + 1)
        let repetitions = 4000       // × 4 blocks = 16 000 starts, 1000 per position
        for _ in 0..<repetitions {
            let indices = Stats.blockBootstrapIndices(count: count, blockLength: blockLength, using: &generator)
            for blockStart in stride(from: 0, to: count, by: blockLength) { starts[indices[blockStart]] += 1 }
        }
        for start in starts {
            XCTAssertEqual(Double(start), 1000, accuracy: 150)      // binomial SD ≈ 31
        }
    }

    func testBlockLengthEdgeCases() {
        var generator = SeededGenerator(seed: 23)
        XCTAssertEqual(Stats.blockBootstrapIndices(count: 0, blockLength: 5, using: &generator), [])
        XCTAssertEqual(Stats.blockBootstrapIndices(count: -4, blockLength: 5, using: &generator), [])
        XCTAssertEqual(Stats.blockBootstrapIndices(count: 7, blockLength: 7, using: &generator), Array(0..<7))
        XCTAssertEqual(Stats.blockBootstrapIndices(count: 7, blockLength: 99, using: &generator), Array(0..<7))
        let iid = Stats.blockBootstrapIndices(count: 200, blockLength: 1, using: &generator)
        XCTAssertEqual(iid.count, 200)
        XCTAssertLessThan(Set(iid).count, 200)
        let nonPositive = Stats.blockBootstrapIndices(count: 50, blockLength: 0, using: &generator)
        XCTAssertEqual(nonPositive.count, 50)
        XCTAssertTrue(nonPositive.allSatisfy { (0..<50).contains($0) })
    }

    func testBlockIndicesAreReproducible() {
        var a = SeededGenerator(seed: 24)
        var b = SeededGenerator(seed: 24)
        XCTAssertEqual(Stats.blockBootstrapIndices(count: 500, blockLength: 60, using: &a),
                       Stats.blockBootstrapIndices(count: 500, blockLength: 60, using: &b))
    }

    /// Why Form Drift uses blocks: for a serially correlated series the ordinary bootstrap understates the
    /// uncertainty of the mean. AR(1) with φ = 0.8 inflates the true standard error by √((1+φ)/(1−φ)) = 3.
    func testBlockBootstrapWidensTheIntervalForAutocorrelatedSeries() throws {
        var generator = SeededGenerator(seed: 25)
        let count = 1200
        var series = [Double]()
        var state = 0.0
        for _ in 0..<count {
            state = 0.8 * state + generator.nextGaussian()
            series.append(state)
        }
        func intervalWidth(blockLength: Int) throws -> Double {
            var means = [Double]()
            for _ in 0..<400 {
                let indices = Stats.blockBootstrapIndices(count: count, blockLength: blockLength, using: &generator)
                means.append(try XCTUnwrap(Stats.mean(indices.map { series[$0] })))
            }
            return try XCTUnwrap(Stats.percentileInterval(means, level: 0.95)).width
        }
        let independent = try intervalWidth(blockLength: 1)
        let blocked = try intervalWidth(blockLength: 50)
        XCTAssertGreaterThan(blocked / independent, 2.0, "blocks of 50 should recover most of the 3× inflation")
        XCTAssertLessThan(blocked / independent, 4.0)
    }
}
