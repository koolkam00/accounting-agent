import XCTest
@testable import Core

/// Reference values: an independent NumPy implementation of the same IRLS scheme —
///
///     beta = np.linalg.lstsq(X, y, rcond=None)[0]
///     loop: r = y - X@beta; s = np.median(np.abs(r))/0.6745
///           w = np.where(np.abs(r) <= delta*s, 1.0, delta*s/np.abs(r))
///           new = np.linalg.lstsq(X*np.sqrt(w)[:,None], y*np.sqrt(w), rcond=None)[0]
///           stop when max|new-beta| <= 1e-8*max(1, max|new|)
///
/// cross-checked against statsmodels 0.15.0 `sm.RLM(y, X, M=HuberT(t=1.345)).fit(maxiter=50, tol=1e-8)`
/// (default MAD scale). statsmodels divides by Φ⁻¹(0.75) = 0.67449 rather than 0.6745, so its scale differs by
/// 3.7e-6 and its coefficients by 2.8e-8 on this data.
final class HuberRegressionTests: XCTestCase {
    /// y = 2 + 0.5·t + N(0, 0.2), with four gross outliers at indices 3, 11, 22, 37.
    private let t = [0.0, 0.256, 0.513, 0.769, 1.026, 1.282, 1.538, 1.795, 2.051, 2.308, 2.564, 2.821, 3.077, 3.333, 3.59, 3.846, 4.103,
                     4.359, 4.615, 4.872, 5.128, 5.385, 5.641, 5.897, 6.154, 6.41, 6.667, 6.923, 7.179, 7.436, 7.692, 7.949, 8.205, 8.462,
                     8.718, 8.974, 9.231, 9.487, 9.744, 10.0]
    private let y = [1.931, 1.984, 2.213, 8.027, 2.261, 2.732, 2.683, 3.001, 2.992, 3.377, 3.032, -1.622, 3.337, 3.591, 3.9, 4.076, 4.026,
                     4.257, 3.989, 4.283, 4.719, 4.853, 12.564, 5.015, 4.722, 5.443, 5.126, 5.336, 5.726, 5.812, 5.638, 5.902, 6.388, 6.26,
                     6.032, 6.902, 6.682, 13.578, 6.397, 6.721]
    private var x: [[Double]] { t.map { [1, $0] } }

    func testMatchesReferenceImplementation() throws {
        let fit = try XCTUnwrap(Regression.huber(x: x, y: y))
        XCTAssertEqual(fit.coefficients[0], 1.9684002330074954, accuracy: 1e-7)
        XCTAssertEqual(fit.coefficients[1], 0.5031803309964471, accuracy: 1e-7)
        XCTAssertEqual(fit.scale, 0.2540098173631519, accuracy: 1e-7)
        XCTAssertTrue(fit.converged)
        XCTAssertTrue((5...20).contains(fit.iterations), "reference needed 10 reweighted solves; got \(fit.iterations)")
        let expectedWeights: [Int: Double] = [3: 0.06023696064395971, 11: 0.06819399936462926, 22: 0.044042307429616706, 24: 0.9961256731013303,
                                              35: 0.8172119601429103, 37: 0.049977589876785626, 38: 0.7201746498271044]
        XCTAssertEqual(fit.weights.count, y.count)
        for (index, weight) in fit.weights.enumerated() {
            XCTAssertEqual(weight, expectedWeights[index] ?? 1, accuracy: 1e-6, "weight \(index)")
        }
    }

    func testAgreesWithStatsmodelsRLM() throws {
        let fit = try XCTUnwrap(Regression.huber(x: x, y: y))
        XCTAssertEqual(fit.coefficients[0], 1.9684002608880826, accuracy: 1e-6)
        XCTAssertEqual(fit.coefficients[1], 0.5031803561543009, accuracy: 1e-6)
        XCTAssertEqual(fit.scale, 0.2540134686965395, accuracy: 1e-5)
    }

    func testLargerDeltaMatchesReferenceAndMovesTowardsLeastSquares() throws {
        let fit = try XCTUnwrap(Regression.huber(x: x, y: y, delta: 2.0))
        XCTAssertEqual(fit.coefficients[0], 1.9730641394285555, accuracy: 1e-7)
        XCTAssertEqual(fit.coefficients[1], 0.5035629114328236, accuracy: 1e-7)
        XCTAssertEqual(fit.scale, 0.24455015118215706, accuracy: 1e-7)
        // OLS on the same data (NumPy): [2.028958823243208, 0.5636382353513584].
        let ordinary = try XCTUnwrap(Regression.ordinaryLeastSquares(x: x, y: y))
        XCTAssertEqual(ordinary[0], 2.028958823243208, accuracy: 1e-9)
        XCTAssertEqual(ordinary[1], 0.5636382353513584, accuracy: 1e-9)
        let huge = try XCTUnwrap(Regression.huber(x: x, y: y, delta: 1e6))
        XCTAssertEqual(huge.coefficients[0], ordinary[0], accuracy: 1e-8, "an enormous delta never down-weights anything")
        XCTAssertEqual(huge.coefficients[1], ordinary[1], accuracy: 1e-8)
        XCTAssertTrue(huge.weights.allSatisfy { $0 == 1 })
    }

    /// Invariant: Huber recovers known coefficients with 10 % gross outliers where OLS does not.
    func testRecoversKnownCoefficientsWithTenPercentGrossOutliersWhereLeastSquaresDoesNot() throws {
        for seed in [1, 2, 3, 4, 5] as [UInt64] {
            var generator = SeededGenerator(seed: seed)
            let count = 200
            var rows = [[Double]]()
            var values = [Double]()
            var outliers = Set<Int>()
            for index in 0..<count {
                let position = 10 * generator.nextUniform()
                var value = 5 + 2 * position + generator.nextGaussian(mean: 0, standardDeviation: 0.5)
                if index % 10 == 0 {                              // exactly 10 %, all on one side, 20–40 units off
                    value += 20 + 20 * generator.nextUniform()
                    outliers.insert(index)
                }
                rows.append([1, position])
                values.append(value)
            }
            let robust = try XCTUnwrap(Regression.huber(x: rows, y: values))
            let ordinary = try XCTUnwrap(Regression.ordinaryLeastSquares(x: rows, y: values))
            XCTAssertTrue(robust.converged, "seed \(seed)")
            XCTAssertEqual(robust.coefficients[0], 5, accuracy: 0.3, "Huber intercept, seed \(seed)")
            XCTAssertEqual(robust.coefficients[1], 2, accuracy: 0.05, "Huber slope, seed \(seed)")
            // The 10 % of one-sided outliers inflate the MAD scale by ≈ 15–30 % over the true noise SD (0.5) —
            // nowhere near the outliers' own size (20–40).
            XCTAssertGreaterThan(robust.scale, 0.45, "seed \(seed)")
            XCTAssertLessThan(robust.scale, 0.75, "seed \(seed)")
            // 10 % of points shifted by ≈ 30 drags the least-squares line up by ≈ 3 somewhere along its length.
            let ordinaryMidError = abs((ordinary[0] + 5 * ordinary[1]) - 15)
            let robustMidError = abs((robust.coefficients[0] + 5 * robust.coefficients[1]) - 15)
            XCTAssertGreaterThan(ordinaryMidError, 2, "OLS is pulled off, seed \(seed)")
            XCTAssertLessThan(robustMidError, 0.2, "seed \(seed)")
            for index in 0..<count {
                if outliers.contains(index) {
                    XCTAssertLessThan(robust.weights[index], 0.1, "outlier \(index) is down-weighted")
                }
                XCTAssertGreaterThanOrEqual(robust.weights[index], 0)
                XCTAssertLessThanOrEqual(robust.weights[index], 1)
            }
            let inlierWeights = (0..<count).filter { !outliers.contains($0) }.map { robust.weights[$0] }
            XCTAssertGreaterThan(Double(inlierWeights.filter { $0 == 1 }.count) / Double(inlierWeights.count), 0.7)
        }
    }

    func testCleanGaussianDataGivesNearlyTheLeastSquaresFit() throws {
        var generator = SeededGenerator(seed: 44)
        let rows: [[Double]] = (0..<300).map { _ in [1, 10 * generator.nextUniform()] }
        let values = rows.map { 5 + 2 * $0[1] + generator.nextGaussian(mean: 0, standardDeviation: 0.5) }
        let robust = try XCTUnwrap(Regression.huber(x: rows, y: values))
        let ordinary = try XCTUnwrap(Regression.ordinaryLeastSquares(x: rows, y: values))
        XCTAssertEqual(robust.coefficients[0], ordinary[0], accuracy: 0.05)
        XCTAssertEqual(robust.coefficients[1], ordinary[1], accuracy: 0.01)
        XCTAssertEqual(robust.scale, 0.5, accuracy: 0.08)
    }

    func testExactDataConvergesImmediatelyWithUnitWeights() throws {
        let rows: [[Double]] = (0..<12).map { [1, Double($0)] }
        let fit = try XCTUnwrap(Regression.huber(x: rows, y: rows.map { 3 - 0.25 * $0[1] }))
        XCTAssertEqual(fit.coefficients[0], 3, accuracy: 1e-10)
        XCTAssertEqual(fit.coefficients[1], -0.25, accuracy: 1e-10)
        XCTAssertEqual(fit.scale, 0, accuracy: 1e-12)
        XCTAssertTrue(fit.converged)
        XCTAssertLessThanOrEqual(fit.iterations, 2)
    }

    func testExactLineWithAMinorityOfOutliersIsRecoveredExactly() throws {
        let rows: [[Double]] = (0..<20).map { [1, Double($0)] }
        var values = rows.map { 1 + 0.5 * $0[1] }
        values[4] += 30
        values[15] -= 12
        let fit = try XCTUnwrap(Regression.huber(x: rows, y: values, maxIterations: 200))
        XCTAssertEqual(fit.coefficients[0], 1, accuracy: 1e-3)
        XCTAssertEqual(fit.coefficients[1], 0.5, accuracy: 1e-4)
        XCTAssertLessThan(fit.weights[4], 0.01)
        XCTAssertLessThan(fit.weights[15], 0.01)
    }

    func testIterationCapIsReportedAsNotConverged() throws {
        let capped = try XCTUnwrap(Regression.huber(x: x, y: y, maxIterations: 1))
        XCTAssertEqual(capped.iterations, 1)
        XCTAssertFalse(capped.converged)
        XCTAssertEqual(capped.weights.count, y.count)
        // One step already moves most of the way from OLS (slope 0.5636) towards the robust answer (0.5032).
        XCTAssertLessThan(capped.coefficients[1], 0.54)
        let loose = try XCTUnwrap(Regression.huber(x: x, y: y, tolerance: 0.1))
        XCTAssertTrue(loose.converged)
        XCTAssertLessThan(loose.iterations, 5)
    }

    func testInvalidArgumentsAndDegenerateDesignsGiveNil() {
        XCTAssertNil(Regression.huber(x: x, y: y, delta: 0))
        XCTAssertNil(Regression.huber(x: x, y: y, delta: -1))
        XCTAssertNil(Regression.huber(x: x, y: y, delta: .nan))
        XCTAssertNil(Regression.huber(x: x, y: y, maxIterations: 0))
        XCTAssertNil(Regression.huber(x: x, y: y, tolerance: 0))
        XCTAssertNil(Regression.huber(x: x, y: Array(y.dropLast())))
        XCTAssertNil(Regression.huber(x: [], y: []))
        XCTAssertNil(Regression.huber(x: [[1, 2, 3], [4, 5, 6]], y: [1, 2]), "under-determined")
        XCTAssertNil(Regression.huber(x: [[1, 2, 2], [1, 3, 3], [1, 5, 5], [1, 9, 9]], y: [1, 2, 3, 4]), "rank-deficient")
        XCTAssertNil(Regression.huber(x: [[1, 1], [1, 2], [1, .nan]], y: [1, 2, 3]))
    }

    /// The Form Drift model shape (§4.5): m(t) = β0 + β1·speed + β2·grade + β3·t, with a burst of bad samples.
    func testFourColumnDriftModelRecoversTheTimeCoefficient() throws {
        var generator = SeededGenerator(seed: 2026)
        let duration = 3600.0
        var rows = [[Double]]()
        var values = [Double]()
        for index in 0..<240 {
            let time = duration * Double(index) / 239
            let speed = 3.3 + 0.3 * generator.nextGaussian()
            let grade = 0.02 * generator.nextGaussian()
            var contactTime = 250 - 15 * (speed - 3.3) + 120 * grade + (14 / duration) * time + generator.nextGaussian(mean: 0, standardDeviation: 3)
            if (100..<112).contains(index) { contactTime += 60 }       // 5 % of samples: a sensor glitch
            rows.append([1, speed, grade, time])
            values.append(contactTime)
        }
        let fit = try XCTUnwrap(Regression.huber(x: rows, y: values))
        XCTAssertTrue(fit.converged)
        XCTAssertEqual(fit.coefficients[3] * duration, 14, accuracy: 2.5, "drift = β3 × duration, ms")
        XCTAssertEqual(fit.coefficients[1], -15, accuracy: 3)
        XCTAssertEqual(fit.coefficients[2], 120, accuracy: 40)
    }
}
