import Foundation

/// Result of `Regression.huber`.
public struct HuberFit: Sendable, Equatable {
    /// One coefficient per design-matrix column.
    public var coefficients: [Double]
    /// Robust residual scale `median(|rᵢ|) / 0.6745` at the returned coefficients (≈ the standard deviation of the
    /// well-behaved residuals). 0 when at least half the observations are fitted exactly.
    public var scale: Double
    /// Final Huber weight of each observation, in `0…1`: 1 inside `±delta·scale`, `delta·scale / |rᵢ|` outside
    /// (so exactly 0 only when `scale` is 0). Small weights mark the observations the fit regarded as outliers.
    public var weights: [Double]
    /// Reweighted solves performed after the ordinary-least-squares start (0 = the start was already exact).
    public var iterations: Int
    /// `false` when `maxIterations` ran out first; the coefficients are then the last iterate.
    public var converged: Bool

    /// Memberwise initialiser (the fit itself comes from `Regression.huber`).
    public init(coefficients: [Double], scale: Double, weights: [Double], iterations: Int, converged: Bool) {
        self.coefficients = coefficients
        self.scale = scale
        self.weights = weights
        self.iterations = iterations
        self.converged = converged
    }
}

extension Regression {
    /// The usual MAD consistency constant written to four places, `Φ⁻¹(0.75)`, as used by R's `MASS::rlm`.
    static let madConsistency = 0.6745

    /// Huber M-estimate of a linear model by iteratively reweighted least squares (IRLS). Observations whose
    /// residual is within `delta` robust standard deviations count fully; beyond that their influence grows only
    /// linearly, so a minority of gross outliers cannot drag the fit the way they drag least squares.
    ///
    /// Algorithm (the same scheme as R's `MASS::rlm` and statsmodels' `RLM` with their default "MAD" scale):
    /// 1. start from ordinary least squares;
    /// 2. residuals `r = y − Xβ`; scale `s = median(|rᵢ|) / 0.6745`, **re-estimated every iteration**
    ///    (the regression form of the MAD: deviations are taken from zero, not from the residual median);
    /// 3. weights `wᵢ = 1` if `|rᵢ| ≤ delta·s`, else `delta·s / |rᵢ|`;
    /// 4. weighted least squares → new `β`; repeat from 2 until the largest coefficient change is
    ///    `≤ tolerance · max(1, max|β|)` or `maxIterations` solves have been done.
    ///
    /// If the scale becomes 0 (at least half the points are fitted exactly) iteration stops and the fit is
    /// reported as converged, with weight 1 on the exactly fitted points and 0 on the rest.
    ///
    /// - Parameters:
    ///   - delta: tuning constant in robust standard deviations. 1.345 gives 95 % efficiency on Gaussian data.
    ///   - maxIterations: cap on reweighted solves (≥ 1).
    ///   - tolerance: convergence threshold on the coefficients (see step 4).
    /// - Returns: `nil` under the same conditions as `ordinaryLeastSquares`, or when `delta`/`tolerance` is not a
    ///   positive finite number or `maxIterations < 1`.
    public static func huber(x: [[Double]], y: [Double], delta: Double = 1.345, maxIterations: Int = 50,
                             tolerance: Double = 1e-8) -> HuberFit? {
        guard delta > 0, delta.isFinite, tolerance > 0, tolerance.isFinite, maxIterations >= 1,
              let design = DesignMatrix(rows: x), design.rowCount == y.count,
              var coefficients = LeastSquaresSolver.solve(matrix: design.values, rows: design.rowCount,
                                                          columns: design.columnCount, rhs: y) else { return nil }
        var iterations = 0
        var converged = false
        while iterations < maxIterations {
            let state = huberState(design: design, y: y, coefficients: coefficients, delta: delta)
            guard state.scale.isFinite else { return nil }      // overflow in the residuals: no honest answer
            guard state.scale > 0 else {
                converged = true
                break
            }
            guard let next = LeastSquaresSolver.solve(matrix: design.values, rows: design.rowCount, columns: design.columnCount,
                                                      rhs: y, rowWeights: state.weights) else { break }
            iterations += 1
            var largestChange = 0.0
            var largestCoefficient = 0.0
            for index in next.indices {
                largestChange = max(largestChange, abs(next[index] - coefficients[index]))
                largestCoefficient = max(largestCoefficient, abs(next[index]))
            }
            coefficients = next
            if largestChange <= tolerance * max(1, largestCoefficient) {
                converged = true
                break
            }
        }
        let final = huberState(design: design, y: y, coefficients: coefficients, delta: delta)
        guard final.scale.isFinite else { return nil }
        return HuberFit(coefficients: coefficients, scale: final.scale, weights: final.weights, iterations: iterations, converged: converged)
    }

    /// Scale and Huber weights of the residuals at `coefficients`.
    private static func huberState(design: DesignMatrix, y: [Double], coefficients: [Double], delta: Double) -> (scale: Double, weights: [Double]) {
        let fitted = design.multiply(coefficients)
        var absoluteResiduals = [Double](repeating: 0, count: y.count)
        for index in y.indices { absoluteResiduals[index] = abs(y[index] - fitted[index]) }
        // The solver has already validated the design and y as finite; `huber` rejects a non-finite scale.
        let scale = (Selection.median(ofFinite: absoluteResiduals) ?? 0) / madConsistency
        let threshold = delta * scale
        let weights = absoluteResiduals.map { residual in
            residual <= threshold || residual == 0 ? 1 : threshold / residual
        }
        return (scale, weights)
    }
}
