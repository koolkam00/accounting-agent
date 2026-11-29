import XCTest
@testable import Core

/// Review tests for `Regression.huber` and the least-squares kernel under it, by methods the implementation does
/// not use: statsmodels on a design of its own, the M-estimator's defining equations checked at the solution,
/// bisection for the one-parameter case, equivariance, and normal equations solved by plain elimination.
///
///     k = np.arange(60);  x1 = np.sin(0.37*k);  x2 = k/50
///     y = 2 + 1.5*x1 - 0.8*x2 + 0.15*np.sin(12.9898*k + 78.233*np.cos(1.7*k))
///     y[[5, 17, 33, 34, 51]] += [9, -7.5, 12, 11, -6]
///     sm.RLM(y, np.column_stack([ones, x1, x2]), M=HuberT(t=1.345)).fit(maxiter=200, tol=1e-12)   # statsmodels 0.15.0
final class HuberIndependentTests: XCTestCase {
    private var design: (x: [[Double]], y: [Double]) {
        var rows = [[Double]]()
        var values = [Double]()
        let bumps: [Int: Double] = [5: 9, 17: -7.5, 33: 12, 34: 11, 51: -6]
        for index in 0..<60 {
            let k = Double(index)
            let x1 = sin(0.37 * k)
            let x2 = k / 50
            rows.append([1, x1, x2])
            values.append(2 + 1.5 * x1 - 0.8 * x2 + 0.15 * sin(12.9898 * k + 78.233 * cos(1.7 * k)) + (bumps[index] ?? 0))
        }
        return (rows, values)
    }

    private func psi(_ u: Double, _ delta: Double) -> Double { min(delta, max(-delta, u)) }

    private func assertAllFinite(_ fit: HuberFit, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(fit.coefficients.allSatisfy(\.isFinite), "coefficients \(fit.coefficients)", file: file, line: line)
        XCTAssertTrue(fit.scale.isFinite && fit.scale >= 0, "scale \(fit.scale)", file: file, line: line)
        XCTAssertTrue(fit.weights.allSatisfy { $0.isFinite && $0 >= 0 && $0 <= 1 }, "weights \(fit.weights)", file: file, line: line)
    }

    // MARK: - External reference

    func testMatchesStatsmodelsOnAThreeColumnDesign() throws {
        let (x, y) = design
        XCTAssertEqual(y[0], 2.0453037783560144, accuracy: 1e-12, "the test rebuilds the reference data")
        XCTAssertEqual(y[2], 3.0653078146361774, accuracy: 1e-12)
        // statsmodels divides the MAD by Φ⁻¹(0.75) = 0.674490 where the implementation (like MASS::rlm) uses 0.6745;
        // the 1.5e-5 relative difference in scale moves the coefficients by a few 1e-7.
        let fit = try XCTUnwrap(Regression.huber(x: x, y: y, maxIterations: 200, tolerance: 1e-12))
        XCTAssertTrue(fit.converged)
        XCTAssertEqual(fit.coefficients[0], 2.050752522539065, accuracy: 2e-6)
        XCTAssertEqual(fit.coefficients[1], 1.507267657687411, accuracy: 2e-6)
        XCTAssertEqual(fit.coefficients[2], -0.8848453227394687, accuracy: 2e-6)
        XCTAssertEqual(fit.scale, 0.16282377443818458, accuracy: 1e-5)
        let wider = try XCTUnwrap(Regression.huber(x: x, y: y, delta: 2.5, maxIterations: 200, tolerance: 1e-12))
        XCTAssertEqual(wider.coefficients[0], 2.0617332430236415, accuracy: 2e-6)
        XCTAssertEqual(wider.coefficients[1], 1.5106937777540288, accuracy: 2e-6)
        XCTAssertEqual(wider.coefficients[2], -0.8985038694708513, accuracy: 2e-6)
        XCTAssertEqual(wider.scale, 0.15755792487546727, accuracy: 1e-5)
        // Least squares on the same data is dragged far away: [2.598, 1.592, −1.302].
        let ordinary = try XCTUnwrap(Regression.ordinaryLeastSquares(x: x, y: y))
        XCTAssertEqual(ordinary[0], 2.5981109886278766, accuracy: 1e-9)
        XCTAssertEqual(ordinary[1], 1.5922385388440894, accuracy: 1e-9)
        XCTAssertEqual(ordinary[2], -1.3023827009642992, accuracy: 1e-9)
        // With the default settings (50 solves, 1e-8) the answer is the same to well below display precision.
        let standard = try XCTUnwrap(Regression.huber(x: x, y: y))
        XCTAssertTrue(standard.converged)
        for index in 0..<3 { XCTAssertEqual(standard.coefficients[index], fit.coefficients[index], accuracy: 1e-6) }
    }

    // MARK: - The definition, checked at the solution

    /// A Huber M-estimate with MAD scale is the simultaneous solution of
    /// `Σᵢ ψ(rᵢ/s)·xᵢⱼ = 0` for every column j (ψ = identity clipped at ±delta) and `s = median|rᵢ| / 0.6745`.
    /// Neither equation mentions weights or iterations, so this does not restate the IRLS loop.
    func testSolutionSatisfiesTheEstimatingEquations() throws {
        let (x, y) = design
        for delta in [0.8, 1.345, 2.0, 3.5] {
            let fit = try XCTUnwrap(Regression.huber(x: x, y: y, delta: delta, maxIterations: 500, tolerance: 1e-13))
            let residuals = try XCTUnwrap(Regression.residuals(x: x, y: y, coefficients: fit.coefficients))
            let scale = try XCTUnwrap(Stats.median(residuals.map { abs($0) })) / 0.6745
            XCTAssertEqual(fit.scale, scale, accuracy: 1e-12 * max(1, scale), "delta \(delta)")
            for column in 0..<3 {
                var score = 0.0
                var magnitude = 0.0
                for row in x.indices {
                    let term = psi(residuals[row] / scale, delta) * x[row][column]
                    score += term
                    magnitude += abs(term)
                }
                XCTAssertEqual(score, 0, accuracy: 1e-8 * magnitude, "column \(column), delta \(delta)")
            }
            // Reported weights are ψ(u)/u.
            for row in x.indices {
                let u = residuals[row] / scale
                XCTAssertEqual(fit.weights[row], u == 0 ? 1 : psi(u, delta) / u, accuracy: 1e-9, "weight \(row)")
            }
        }
    }

    /// One parameter (a robust mean): the estimating equation `g(μ) = Σ ψ((yᵢ − μ)/s(μ)) = 0` is solved here by
    /// bisection, a method with nothing in common with reweighted least squares.
    func testInterceptOnlyFitMatchesBisectionOnTheEstimatingEquation() throws {
        var generator = SeededGenerator(seed: 808)
        for trial in 0..<5 {
            var values = (0..<41).map { _ in generator.nextGaussian(mean: 250, standardDeviation: 6) }
            for index in 0..<(3 + trial) { values[index * 5] += 40 + 10 * Double(index) }         // one-sided outliers
            func score(_ mu: Double) -> Double {
                let scale = (Stats.median(values.map { abs($0 - mu) }) ?? 0) / 0.6745
                return values.reduce(0) { $0 + psi(($1 - mu) / scale, 1.345) }
            }
            var low = try XCTUnwrap(Stats.quantile(values, 0.25))
            var high = try XCTUnwrap(Stats.quantile(values, 0.75))
            XCTAssertGreaterThan(score(low), 0)
            XCTAssertLessThan(score(high), 0)
            for _ in 0..<200 {
                let middle = (low + high) / 2
                if score(middle) > 0 { low = middle } else { high = middle }
            }
            let fit = try XCTUnwrap(Regression.huber(x: values.map { _ in [1.0] }, y: values, maxIterations: 500, tolerance: 1e-13))
            XCTAssertEqual(fit.coefficients[0], (low + high) / 2, accuracy: 1e-7, "trial \(trial)")
            let mean = try XCTUnwrap(Stats.mean(values))
            let median = try XCTUnwrap(Stats.median(values))
            XCTAssertLessThan(abs(fit.coefficients[0] - median), abs(mean - median), "between the median and the mean, nearer the median")
        }
    }

    // MARK: - Perfect fits (zero MAD)

    /// "Huber fit handles a perfect fit (zero MAD) without dividing by zero": every way the scale can be exactly
    /// zero or indistinguishable from it must give finite numbers, weights in 0…1 and a converged flag.
    func testPerfectFitsNeverDivideByZero() throws {
        let line: [[Double]] = (0..<24).map { [1, Double($0)] }
        // 1. Residuals exactly zero from the first solve.
        let zeros = try XCTUnwrap(Regression.huber(x: line, y: [Double](repeating: 0, count: 24)))
        assertAllFinite(zeros)
        XCTAssertEqual(zeros.scale, 0)
        XCTAssertEqual(zeros.iterations, 0)
        XCTAssertTrue(zeros.converged)
        XCTAssertTrue(zeros.weights.allSatisfy { $0 == 1 })
        XCTAssertEqual(zeros.coefficients.map { abs($0) }, [0, 0])
        // 2. An exact line: residuals are zero or a few ulp, depending on rounding.
        for (intercept, slope) in [(3.0, 2.0), (-250.0, 0.125), (1e6, -1e-3), (0.1, 0.7)] {
            let fit = try XCTUnwrap(Regression.huber(x: line, y: line.map { intercept + slope * $0[1] }))
            assertAllFinite(fit)
            XCTAssertTrue(fit.converged, "intercept \(intercept)")
            XCTAssertEqual(fit.coefficients[0], intercept, accuracy: 1e-9 * max(1, abs(intercept)))
            XCTAssertEqual(fit.coefficients[1], slope, accuracy: 1e-9 * max(1, abs(intercept)))
            XCTAssertLessThan(fit.scale, 1e-9 * max(1, abs(intercept)))
            XCTAssertLessThanOrEqual(fit.iterations, 3)
        }
        // 3. A constant with only an intercept, and with a redundant-looking but independent regressor.
        let constant = try XCTUnwrap(Regression.huber(x: (0..<9).map { _ in [1.0] }, y: [Double](repeating: 172, count: 9)))
        assertAllFinite(constant)
        XCTAssertEqual(constant.coefficients[0], 172, accuracy: 1e-10)
        let flat = try XCTUnwrap(Regression.huber(x: line, y: [Double](repeating: 172, count: 24)))
        assertAllFinite(flat)
        XCTAssertEqual(flat.coefficients[0], 172, accuracy: 1e-9)
        XCTAssertEqual(flat.coefficients[1], 0, accuracy: 1e-10)
        // 4. An exact line with a minority of gross outliers: the scale collapses towards zero as the fit
        //    converges on the majority. The default 50 iterations are enough, and nothing blows up on the way.
        var spoiled = line.map { 40 - 1.5 * $0[1] }
        spoiled[2] += 500
        spoiled[9] -= 80
        spoiled[10] -= 85
        spoiled[20] += 1e4
        let robust = try XCTUnwrap(Regression.huber(x: line, y: spoiled))
        assertAllFinite(robust)
        XCTAssertTrue(robust.converged)
        XCTAssertEqual(robust.coefficients[0], 40, accuracy: 1e-5)
        XCTAssertEqual(robust.coefficients[1], -1.5, accuracy: 1e-6)
        for outlier in [2, 9, 10, 20] { XCTAssertLessThan(robust.weights[outlier], 1e-6) }
        // 5. Exactly as many observations as coefficients: least squares interpolates, nothing is left to weigh.
        let saturated = try XCTUnwrap(Regression.huber(x: [[1, 0], [1, 1]], y: [5, 7]))
        assertAllFinite(saturated)
        XCTAssertEqual(saturated.coefficients[0], 5, accuracy: 1e-12)
        XCTAssertEqual(saturated.coefficients[1], 2, accuracy: 1e-12)
    }

    // MARK: - Equivariance

    /// Regression equivariance: `y → c·y + X·γ` moves the coefficients to `c·β + γ` and the scale to `|c|·s`;
    /// rescaling a column rescales its coefficient inversely. The weights do not change at all.
    func testFitIsEquivariantUnderAffineChangesOfTheData() throws {
        let (x, y) = design
        let base = try XCTUnwrap(Regression.huber(x: x, y: y, maxIterations: 300, tolerance: 1e-13))
        let gamma = [10.0, -3, 0.25]
        for c in [-2.5, 0.01, 1000] {
            let shifted = x.indices.map { c * y[$0] + (Regression.predict(row: x[$0], coefficients: gamma) ?? .nan) }
            let fit = try XCTUnwrap(Regression.huber(x: x, y: shifted, maxIterations: 300, tolerance: 1e-13))
            for index in 0..<3 {
                XCTAssertEqual(fit.coefficients[index], c * base.coefficients[index] + gamma[index], accuracy: 1e-7 * max(1, abs(c)), "c = \(c)")
            }
            XCTAssertEqual(fit.scale, abs(c) * base.scale, accuracy: 1e-7 * max(1, abs(c)))
            for row in x.indices { XCTAssertEqual(fit.weights[row], base.weights[row], accuracy: 1e-6) }
        }
        // Seconds → hours in the last column (the Form Drift time regressor): β₃ grows by 3600, nothing else moves.
        let rescaled = x.map { [$0[0], $0[1], $0[2] / 3600] }
        let fit = try XCTUnwrap(Regression.huber(x: rescaled, y: y, maxIterations: 300, tolerance: 1e-13))
        XCTAssertEqual(fit.coefficients[0], base.coefficients[0], accuracy: 1e-7)
        XCTAssertEqual(fit.coefficients[1], base.coefficients[1], accuracy: 1e-7)
        XCTAssertEqual(fit.coefficients[2] / 3600, base.coefficients[2], accuracy: 1e-7)
        XCTAssertEqual(fit.scale, base.scale, accuracy: 1e-9)
    }

    // MARK: - Least-squares kernel

    /// Normal equations `XᵀWX·β = XᵀWy` solved by Gauss–Jordan elimination with partial pivoting.
    private func normalEquationsSolution(x: [[Double]], y: [Double], weights: [Double]) -> [Double] {
        let columns = x[0].count
        var augmented = [[Double]](repeating: [Double](repeating: 0, count: columns + 1), count: columns)
        for row in x.indices {
            for i in 0..<columns {
                for j in 0..<columns { augmented[i][j] += weights[row] * x[row][i] * x[row][j] }
                augmented[i][columns] += weights[row] * x[row][i] * y[row]
            }
        }
        for pivot in 0..<columns {
            let best = (pivot..<columns).max { abs(augmented[$0][pivot]) < abs(augmented[$1][pivot]) } ?? pivot
            augmented.swapAt(pivot, best)
            for row in 0..<columns where row != pivot {
                let factor = augmented[row][pivot] / augmented[pivot][pivot]
                for column in pivot...columns { augmented[row][column] -= factor * augmented[pivot][column] }
            }
        }
        return (0..<columns).map { augmented[$0][columns] / augmented[$0][$0] }
    }

    func testLeastSquaresMatchesNormalEquationsOnRandomWellConditionedProblems() throws {
        var generator = SeededGenerator(seed: 515)
        for trial in 0..<40 {
            let columns = 1 + trial % 5
            let rows = columns + 1 + Int(RandomSampling.uniformIndex(below: 30, using: &generator))
            let x: [[Double]] = (0..<rows).map { _ in (0..<columns).map { $0 == 0 ? 1 : generator.nextGaussian() } }
            let y = (0..<rows).map { _ in generator.nextGaussian(mean: 3, standardDeviation: 2) }
            let weights = (0..<rows).map { _ in 0.1 + generator.nextUniform() }
            let ordinary = try XCTUnwrap(Regression.ordinaryLeastSquares(x: x, y: y), "trial \(trial)")
            let weighted = try XCTUnwrap(Regression.weightedLeastSquares(x: x, y: y, weights: weights))
            let expectedOrdinary = normalEquationsSolution(x: x, y: y, weights: [Double](repeating: 1, count: rows))
            let expectedWeighted = normalEquationsSolution(x: x, y: y, weights: weights)
            for column in 0..<columns {
                XCTAssertEqual(ordinary[column], expectedOrdinary[column], accuracy: 1e-9, "trial \(trial)")
                XCTAssertEqual(weighted[column], expectedWeighted[column], accuracy: 1e-9, "trial \(trial)")
            }
        }
    }

    /// An integer weight is the same as repeating the row that many times; a zero weight removes it.
    func testIntegerWeightsEqualRepeatedRows() throws {
        var generator = SeededGenerator(seed: 516)
        let x: [[Double]] = (0..<15).map { _ in [1, generator.nextGaussian(), generator.nextUniform()] }
        let y = x.map { 4 - $0[1] + 2 * $0[2] + generator.nextGaussian() }
        let counts = (0..<15).map { _ in Int(RandomSampling.uniformIndex(below: 4, using: &generator)) }      // 0…3
        var repeatedX = [[Double]]()
        var repeatedY = [Double]()
        for row in x.indices {
            for _ in 0..<counts[row] {
                repeatedX.append(x[row])
                repeatedY.append(y[row])
            }
        }
        let weighted = try XCTUnwrap(Regression.weightedLeastSquares(x: x, y: y, weights: counts.map(Double.init)))
        let repeated = try XCTUnwrap(Regression.ordinaryLeastSquares(x: repeatedX, y: repeatedY))
        for column in 0..<3 { XCTAssertEqual(weighted[column], repeated[column], accuracy: 1e-11) }
    }

    /// Fitting a degree-7 polynomial on 0…1 (condition number ≈ 1e7, where normal equations lose all but a few
    /// digits) still returns the generating coefficients, and permuting the columns permutes the answer.
    func testIllConditionedPolynomialAndColumnOrder() throws {
        let truth = [1.0, -2, 3, -4, 5, -6, 7, -8]
        let x: [[Double]] = (0..<60).map { index in (0..<8).map { pow(Double(index) / 59, Double($0)) } }
        let y = x.map { row in zip(row, truth).reduce(0) { $0 + $1.0 * $1.1 } }
        let fit = try XCTUnwrap(Regression.ordinaryLeastSquares(x: x, y: y))
        for index in truth.indices { XCTAssertEqual(fit[index], truth[index], accuracy: 1e-6, "coefficient \(index)") }
        let order = [5, 2, 7, 0, 3, 6, 1, 4]
        let permuted = try XCTUnwrap(Regression.ordinaryLeastSquares(x: x.map { row in order.map { row[$0] } }, y: y))
        for (position, original) in order.enumerated() { XCTAssertEqual(permuted[position], truth[original], accuracy: 1e-6) }
    }
}
