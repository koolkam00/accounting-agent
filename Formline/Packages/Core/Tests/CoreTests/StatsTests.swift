import XCTest
@testable import Core

/// Reference values: NumPy 2.5.5 / SciPy 1.18.1.
///
///     x = [45.41, 53.22, 52.15, 62.9, 43.25, 36.96, 46.78, 50.84, 49.93, 46.6, 44.69, 65.35, 51.19, 41.85, 44.28]
///     np.mean(x); np.median(x); np.quantile(x, q, method='linear')      # Hyndman & Fan type 7
///     scipy.stats.iqr(x); np.std(x, ddof=1); np.var(x, ddof=1)
///     scipy.stats.median_abs_deviation(x)                               # unscaled
///     1 / scipy.stats.norm.ppf(0.75)                                    # madToSigma
final class StatsTests: XCTestCase {
    private let sample = [45.41, 53.22, 52.15, 62.9, 43.25, 36.96, 46.78, 50.84, 49.93, 46.6, 44.69, 65.35, 51.19, 41.85, 44.28]
    private let tolerance = 1e-12

    func testMeanAndMedianMatchReference() throws {
        XCTAssertEqual(try XCTUnwrap(Stats.mean(sample)), 49.026666666666664, accuracy: tolerance)
        XCTAssertEqual(try XCTUnwrap(Stats.median(sample)), 46.78, accuracy: tolerance)
    }

    func testQuantileIsType7LinearInterpolation() throws {
        let expected: [(q: Double, value: Double)] = [
            (0.0, 36.96), (0.1, 42.410000000000004), (0.25, 44.485), (0.5, 46.78),
            (0.75, 51.67), (0.9, 59.02799999999999), (0.975, 64.49249999999999), (1.0, 65.35),
        ]
        for entry in expected {
            XCTAssertEqual(try XCTUnwrap(Stats.quantile(sample, entry.q)), entry.value, accuracy: tolerance, "q = \(entry.q)")
        }
    }

    func testQuantileHandComputedExample() throws {
        // n = 4: h = 3·q. q = 0.25 → h = 0.75 → 10 + 0.75·(20 − 10) = 17.5.
        XCTAssertEqual(try XCTUnwrap(Stats.quantile([40, 10, 30, 20], 0.25)), 17.5, accuracy: tolerance)
        XCTAssertEqual(try XCTUnwrap(Stats.quantile([40, 10, 30, 20], 0.5)), 25, accuracy: tolerance)
    }

    func testEvenCountMedianAveragesTheMiddlePair() throws {
        let even = Array(sample.prefix(8))
        XCTAssertEqual(try XCTUnwrap(Stats.median(even)), 48.81, accuracy: tolerance)
        XCTAssertEqual(try XCTUnwrap(Stats.quantile(even, 0.3)), 45.547, accuracy: tolerance)
        XCTAssertEqual(try XCTUnwrap(Stats.mad(even)), 3.905000000000001, accuracy: tolerance)
    }

    func testSpreadStatisticsMatchReference() throws {
        XCTAssertEqual(try XCTUnwrap(Stats.iqr(sample)), 7.185000000000002, accuracy: tolerance)
        XCTAssertEqual(try XCTUnwrap(Stats.standardDeviation(sample)), 7.5160634326627065, accuracy: tolerance)
        XCTAssertEqual(try XCTUnwrap(Stats.variance(sample)), 56.4912095238095, accuracy: 1e-11)
        XCTAssertEqual(try XCTUnwrap(Stats.coefficientOfVariation(sample)), 0.15330561801732473, accuracy: tolerance)
        XCTAssertEqual(try XCTUnwrap(Stats.mad(sample)), 4.060000000000002, accuracy: tolerance)
        XCTAssertEqual(Stats.madToSigma, 1.482602218505602, accuracy: 1e-15)
    }

    func testPercentileIntervalMatchesReferenceQuantiles() throws {
        let interval = try XCTUnwrap(Stats.percentileInterval(sample, level: 0.95))
        XCTAssertEqual(interval.lower, 38.6715, accuracy: tolerance)
        XCTAssertEqual(interval.upper, 64.49249999999999, accuracy: tolerance)
        let half = try XCTUnwrap(Stats.percentileInterval(sample, level: 0.5))
        XCTAssertEqual(half.lower, 44.485, accuracy: tolerance)
        XCTAssertEqual(half.upper, 51.67, accuracy: tolerance)
        for level in [0.0, 1.0, -0.1, 1.5, Double.nan] {
            XCTAssertNil(Stats.percentileInterval(sample, level: level), "level \(level)")
        }
        XCTAssertNil(Stats.percentileInterval([], level: 0.95))
    }

    func testEmptyInputGivesNilEverywhere() {
        XCTAssertNil(Stats.mean([]))
        XCTAssertNil(Stats.median([]))
        XCTAssertNil(Stats.quantile([], 0.5))
        XCTAssertNil(Stats.iqr([]))
        XCTAssertNil(Stats.variance([]))
        XCTAssertNil(Stats.standardDeviation([]))
        XCTAssertNil(Stats.coefficientOfVariation([]))
        XCTAssertNil(Stats.mad([]))
    }

    func testSingleValue() {
        XCTAssertEqual(Stats.mean([7]), 7)
        XCTAssertEqual(Stats.median([7]), 7)
        XCTAssertEqual(Stats.quantile([7], 0.9), 7)
        XCTAssertEqual(Stats.iqr([7]), 0)
        XCTAssertEqual(Stats.mad([7]), 0)
        XCTAssertNil(Stats.standardDeviation([7]), "a sample standard deviation needs two values")
        XCTAssertNil(Stats.coefficientOfVariation([7]))
    }

    func testNonFiniteInputGivesNilInsteadOfNaN() {
        for bad in [[1, .nan, 3], [1, .infinity, 3], [-.infinity]] as [[Double]] {
            XCTAssertNil(Stats.mean(bad))
            XCTAssertNil(Stats.median(bad))
            XCTAssertNil(Stats.quantile(bad, 0.5))
            XCTAssertNil(Stats.iqr(bad))
            XCTAssertNil(Stats.standardDeviation(bad))
            XCTAssertNil(Stats.coefficientOfVariation(bad))
            XCTAssertNil(Stats.mad(bad))
            XCTAssertNil(Stats.percentileInterval(bad, level: 0.9))
        }
    }

    func testQuantileRejectsProbabilitiesOutsideUnitInterval() {
        XCTAssertNil(Stats.quantile(sample, -0.01))
        XCTAssertNil(Stats.quantile(sample, 1.01))
        XCTAssertNil(Stats.quantile(sample, .nan))
    }

    func testCoefficientOfVariationUsesAbsoluteMeanAndRejectsZeroMean() throws {
        XCTAssertEqual(try XCTUnwrap(Stats.coefficientOfVariation([-9, -10, -11])), 0.1, accuracy: tolerance)
        XCTAssertNil(Stats.coefficientOfVariation([-1, 0, 1]))
    }

    func testVarianceIsStableForLargeOffsets() throws {
        // 1e9 + {1, 2, 3, 4}: a naive Σx² − n·x̄² formula loses every significant digit here.
        let values: [Double] = [1e9 + 1, 1e9 + 2, 1e9 + 3, 1e9 + 4]
        XCTAssertEqual(try XCTUnwrap(Stats.variance(values)), 5.0 / 3.0, accuracy: 1e-9)
        XCTAssertEqual(Stats.variance([3, 3, 3]), 0)
    }

    func testOrderOfInputDoesNotMatter() {
        let reversed = Array(sample.reversed())
        XCTAssertEqual(Stats.median(sample), Stats.median(reversed))
        XCTAssertEqual(Stats.iqr(sample), Stats.iqr(reversed))
        XCTAssertEqual(Stats.mad(sample), Stats.mad(reversed))
    }

    func testMadIgnoresAGrossOutlierWhereStandardDeviationDoesNot() throws {
        let clean = [10.0, 10.2, 9.8, 10.1, 9.9, 10.0, 10.3]
        let withOutlier = clean + [500]
        let madClean = try XCTUnwrap(Stats.mad(clean))
        let madOutlier = try XCTUnwrap(Stats.mad(withOutlier))
        XCTAssertLessThan(abs(madOutlier - madClean), 0.1)
        XCTAssertGreaterThan(try XCTUnwrap(Stats.standardDeviation(withOutlier)), 100)
    }

    // MARK: - Selection (the O(n) median used inside the Huber fit)

    func testSelectionMedianEqualsSortedMedian() throws {
        var generator = SeededGenerator(seed: 606)
        var cases: [[Double]] = [
            [5], [2, 1], [3, 1, 2], [4, 4, 4, 4], [1, 2, 3, 4, 5, 6], [6, 5, 4, 3, 2, 1], [0, 0, 1, 1, 0, 1, 0],
            [-1.5, 2.5, -1.5, 2.5], sample, Array(sample.prefix(8)), [.infinity, 1, 2, -.infinity],
        ]
        for count in [7, 8, 31, 100, 257, 1000] {
            cases.append((0..<count).map { _ in generator.nextGaussian() })
            cases.append((0..<count).map { _ in Double(RandomSampling.uniformIndex(below: 5, using: &generator)) })      // many ties
            cases.append((0..<count).map(Double.init))                                                                     // already sorted
            cases.append((0..<count).map { Double(count - $0) })                                                           // reversed
        }
        for values in cases {
            let sorted = values.sorted()
            let expected = sorted.count % 2 == 1 ? sorted[sorted.count / 2] : (sorted[sorted.count / 2 - 1] + sorted[sorted.count / 2]) / 2
            XCTAssertEqual(try XCTUnwrap(Selection.median(ofFinite: values)), expected, "count \(values.count)")
        }
        XCTAssertNil(Selection.median(ofFinite: []))
    }

    func testSelectPlacesTheRequestedOrderStatistic() {
        var generator = SeededGenerator(seed: 607)
        let values = (0..<200).map { _ in (generator.nextGaussian() * 4).rounded() }       // integers with ties
        let sorted = values.sorted()
        for index in [0, 1, 57, 100, 198, 199] {
            var scratch = values
            scratch.withUnsafeMutableBufferPointer { Selection.select($0, index: index) }
            XCTAssertEqual(scratch[index], sorted[index])
            XCTAssertTrue(scratch[..<index].allSatisfy { $0 <= scratch[index] })
            XCTAssertTrue(scratch[(index + 1)...].allSatisfy { $0 >= scratch[index] })
            XCTAssertEqual(scratch.sorted(), sorted, "a permutation of the input")
        }
        var untouched = values
        untouched.withUnsafeMutableBufferPointer { Selection.select($0, index: 500) }
        XCTAssertEqual(untouched, values, "an out-of-range index is ignored")
    }
}
