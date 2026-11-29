import XCTest
@testable import Core

/// Reference values: NumPy 2.5.5.
///
///     beta = np.linalg.lstsq(X, y, rcond=None)[0]                                   # OLS (SVD based)
///     np.linalg.lstsq(X*np.sqrt(w)[:,None], y*np.sqrt(w), rcond=None)[0]            # WLS
/// on the Form-Drift-shaped design below: columns [1, speed m/s, grade, t seconds], condition number ≈ 1.1e5.
final class RegressionTests: XCTestCase {
    private let x: [[Double]] = [
        [1.0, 3.959, 0.0066, 0.0], [1.0, 3.352, 0.005, 327.3], [1.0, 3.23, 0.0209, 654.5], [1.0, 3.106, 0.0077, 981.8],
        [1.0, 2.311, -0.0037, 1309.1], [1.0, 3.151, 0.0088, 1636.4], [1.0, 3.528, -0.0411, 1963.6], [1.0, 2.96, -0.0164, 2290.9],
        [1.0, 4.263, 0.0167, 2618.2], [1.0, 3.083, 0.0347, 2945.5], [1.0, 3.885, -0.0207, 3272.7], [1.0, 3.024, 0.0172, 3600.0],
    ]
    private let y = [195.495, 200.761, 205.283, 207.15, 215.912, 211.512, 200.247, 209.272, 200.631, 221.601, 205.835, 217.608]

    private func assertCoefficients(_ actual: [Double]?, _ expected: [Double], relative: Double, file: StaticString = #filePath, line: UInt = #line) {
        guard let actual else { return XCTFail("no solution", file: file, line: line) }
        XCTAssertEqual(actual.count, expected.count, file: file, line: line)
        for (index, pair) in zip(actual, expected).enumerated() {
            XCTAssertEqual(pair.0, pair.1, accuracy: relative * max(1, abs(pair.1)), "coefficient \(index)", file: file, line: line)
        }
    }

    func testOrdinaryLeastSquaresMatchesNumpy() {
        assertCoefficients(Regression.ordinaryLeastSquares(x: x, y: y),
                           [235.76165680491442, -10.709152492668839, 134.5613382430975, 0.003895575171444755], relative: 1e-10)
    }

    func testWeightedLeastSquaresMatchesNumpy() {
        let weights = [0.804, 0.265, 0.88, 0.235, 0.543, 0.746, 0.711, 0.276, 0.406, 0.952, 0.233, 0.636]
        assertCoefficients(Regression.weightedLeastSquares(x: x, y: y, weights: weights),
                           [236.26145560932824, -10.787289563639114, 144.47619856721695, 0.0038680579869217165], relative: 1e-10)
    }

    func testUnitWeightsEqualOrdinaryLeastSquaresAndZeroWeightDropsARow() {
        let ordinary = Regression.ordinaryLeastSquares(x: x, y: y) ?? []
        assertCoefficients(Regression.weightedLeastSquares(x: x, y: y, weights: [Double](repeating: 1, count: y.count)), ordinary, relative: 1e-12)
        assertCoefficients(Regression.weightedLeastSquares(x: x, y: y, weights: [Double](repeating: 7.5, count: y.count)), ordinary, relative: 1e-11)
        var weights = [Double](repeating: 1, count: y.count)
        weights[4] = 0
        var reducedX = x
        var reducedY = y
        reducedX.remove(at: 4)
        reducedY.remove(at: 4)
        assertCoefficients(Regression.weightedLeastSquares(x: x, y: y, weights: weights),
                           Regression.ordinaryLeastSquares(x: reducedX, y: reducedY) ?? [], relative: 1e-10)
    }

    func testRecoversExactCoefficientsFromNoiseFreeData() {
        let truth = [240.0, -12, 150, 0.004]
        let exact = x.map { row in zip(row, truth).reduce(0) { $0 + $1.0 * $1.1 } }
        assertCoefficients(Regression.ordinaryLeastSquares(x: x, y: exact), truth, relative: 1e-10)
        // Square system: as many observations as coefficients.
        assertCoefficients(Regression.ordinaryLeastSquares(x: Array(x.prefix(4)), y: Array(exact.prefix(4))), truth, relative: 1e-8)
    }

    func testSimpleLineHandComputed() {
        // y = 1 + 2x through (0,1), (1,3), (2,5) plus one point off the line: closed form for a 2-parameter fit.
        let xs = [0.0, 1, 2, 3]
        let ys = [1.0, 3, 5, 9]
        // x̄ = 1.5, ȳ = 4.5, Sxy = 13, Sxx = 5 → slope 2.6, intercept 0.6.
        assertCoefficients(Regression.ordinaryLeastSquares(x: xs.map { [1, $0] }, y: ys), [0.6, 2.6], relative: 1e-12)
        assertCoefficients(Regression.ordinaryLeastSquares(x: xs.map { [$0] }, y: ys), [(0 + 3 + 10 + 27) / 14.0], relative: 1e-12)
    }

    func testResidualsAreOrthogonalToEveryColumn() throws {
        let beta = try XCTUnwrap(Regression.ordinaryLeastSquares(x: x, y: y))
        let residuals = try XCTUnwrap(Regression.residuals(x: x, y: y, coefficients: beta))
        for column in 0..<4 {
            let dot = zip(x, residuals).reduce(0) { $0 + $1.0[column] * $1.1 }
            let scale = x.reduce(0) { $0 + abs($1[column]) }
            XCTAssertEqual(dot / scale, 0, accuracy: 1e-9, "column \(column)")
        }
    }

    /// Columns on wildly different scales (seconds up to 1e5, grades around 1e-3) must not be mistaken for rank deficiency.
    func testBadlyScaledColumnsAreSolved() {
        var generator = SeededGenerator(seed: 17)
        let rows: [[Double]] = (0..<50).map { index in
            [1, 1e5 * Double(index) / 49, 1e-3 * generator.nextGaussian(), 3 + 0.3 * generator.nextGaussian()]
        }
        let truth = [200.0, 2e-5, 4000, -12]
        let values = rows.map { row in zip(row, truth).reduce(0) { $0 + $1.0 * $1.1 } }
        assertCoefficients(Regression.ordinaryLeastSquares(x: rows, y: values), truth, relative: 1e-8)
    }

    func testNearlyCollinearButFullRankStillPredictsWell() throws {
        // x values around 1e6 make the intercept and slope columns almost parallel (but not to 1e-10).
        let xs = (0..<20).map { 1e6 + Double($0) }
        let ys = xs.map { 3 + 2 * $0 }
        let rows = xs.map { [1, $0] }
        let beta = try XCTUnwrap(Regression.ordinaryLeastSquares(x: rows, y: ys))
        let fitted = try XCTUnwrap(Regression.predict(x: rows, coefficients: beta))
        for (value, expected) in zip(fitted, ys) { XCTAssertEqual(value, expected, accuracy: 1e-4) }
    }

    func testReturnsNilWhenRankDeficientOrUnderDetermined() {
        // Under-determined: 2 observations, 3 coefficients.
        XCTAssertNil(Regression.ordinaryLeastSquares(x: [[1, 2, 3], [4, 5, 6]], y: [1, 2]))
        // Duplicate column.
        XCTAssertNil(Regression.ordinaryLeastSquares(x: [[1, 2, 2], [1, 3, 3], [1, 5, 5], [1, 9, 9]], y: [1, 2, 3, 4]))
        // A column that is a linear combination of two others (c = 2a − 3b).
        let dependent: [[Double]] = (0..<8).map { index in
            let a = Double(index), b = Double(index * index) + 1
            return [a, b, 2 * a - 3 * b]
        }
        XCTAssertNil(Regression.ordinaryLeastSquares(x: dependent, y: [1, 2, 3, 4, 5, 6, 7, 8]))
        // Zero column, constant regressor next to an intercept.
        XCTAssertNil(Regression.ordinaryLeastSquares(x: [[1, 0], [2, 0], [3, 0]], y: [1, 2, 3]))
        XCTAssertNil(Regression.ordinaryLeastSquares(x: [[1, 4], [1, 4], [1, 4]], y: [1, 2, 3]))
        // Weights that leave too few effective rows.
        XCTAssertNil(Regression.weightedLeastSquares(x: [[1, 1], [1, 2], [1, 3]], y: [1, 2, 3], weights: [1, 0, 0]))
        XCTAssertNil(Regression.weightedLeastSquares(x: [[1, 1], [1, 2], [1, 3]], y: [1, 2, 3], weights: [0, 0, 0]))
    }

    func testReturnsNilForMalformedInput() {
        XCTAssertNil(Regression.ordinaryLeastSquares(x: [], y: []))
        XCTAssertNil(Regression.ordinaryLeastSquares(x: [[], []], y: [1, 2]))
        XCTAssertNil(Regression.ordinaryLeastSquares(x: [[1, 2], [1]], y: [1, 2]), "ragged rows")
        XCTAssertNil(Regression.ordinaryLeastSquares(x: [[1, 2], [1, 3]], y: [1, 2, 3]), "row count ≠ y count")
        XCTAssertNil(Regression.ordinaryLeastSquares(x: [[1, .nan], [1, 3], [1, 4]], y: [1, 2, 3]))
        XCTAssertNil(Regression.ordinaryLeastSquares(x: [[1, 2], [1, 3], [1, 4]], y: [1, .infinity, 3]))
        XCTAssertNil(Regression.weightedLeastSquares(x: [[1, 2], [1, 3], [1, 4]], y: [1, 2, 3], weights: [1, 1]))
        XCTAssertNil(Regression.weightedLeastSquares(x: [[1, 2], [1, 3], [1, 4]], y: [1, 2, 3], weights: [1, -1, 1]))
        XCTAssertNil(Regression.weightedLeastSquares(x: [[1, 2], [1, 3], [1, 4]], y: [1, 2, 3], weights: [1, .nan, 1]))
    }

    func testPredictAndResiduals() {
        XCTAssertEqual(Regression.predict(x: [[1, 2], [1, -1]], coefficients: [0.5, 3]), [6.5, -2.5])
        XCTAssertEqual(Regression.predict(row: [1, 2, 3], coefficients: [1, 10, 100]), 321)
        XCTAssertEqual(Regression.predict(x: [], coefficients: [1, 2]), [])
        XCTAssertNil(Regression.predict(x: [[1, 2], [1]], coefficients: [0.5, 3]))
        XCTAssertNil(Regression.predict(row: [1, 2, 3], coefficients: [1, 2]))
        XCTAssertEqual(Regression.residuals(x: [[1, 2], [1, -1]], y: [7, -2], coefficients: [0.5, 3]), [0.5, 0.5])
        XCTAssertNil(Regression.residuals(x: [[1, 2]], y: [7, -2], coefficients: [0.5, 3]))
    }
}
