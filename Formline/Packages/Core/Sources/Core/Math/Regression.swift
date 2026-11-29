import Foundation

/// Linear regression. The design matrix is a list of observation rows; the caller adds an intercept column of
/// ones when the model has an intercept (e.g. Form Drift rows are `[1, speed, grade, t]`).
public enum Regression {
    /// Ordinary least squares: the `β` minimising `Σ (yᵢ − xᵢ·β)²`.
    ///
    /// Solved by column-scaled Householder QR with column pivoting (numerically stable; the normal equations are
    /// never formed). Returns `nil` instead of an unreliable answer when the problem is
    /// - mis-shaped: no rows, no columns, ragged rows, or `x.count != y.count`;
    /// - under-determined: fewer observations than coefficients;
    /// - rank-deficient: a column is zero or a linear combination of the others (to a relative 1e-10);
    /// - non-finite: any NaN or ±∞ in `x` or `y`.
    public static func ordinaryLeastSquares(x: [[Double]], y: [Double]) -> [Double]? {
        weightedLeastSquares(x: x, y: y, weights: nil)
    }

    /// Weighted least squares: the `β` minimising `Σ wᵢ·(yᵢ − xᵢ·β)²`. Weights must be finite and ≥ 0; rows with
    /// weight 0 are ignored. Same `nil` rules as `ordinaryLeastSquares`, applied to the weighted problem.
    public static func weightedLeastSquares(x: [[Double]], y: [Double], weights: [Double]?) -> [Double]? {
        guard let design = DesignMatrix(rows: x), design.rowCount == y.count else { return nil }
        return LeastSquaresSolver.solve(matrix: design.values, rows: design.rowCount, columns: design.columnCount,
                                        rhs: y, rowWeights: weights)
    }

    /// Fitted values `xᵢ·β` for every row. `nil` when any row's length differs from `coefficients.count`.
    public static func predict(x: [[Double]], coefficients: [Double]) -> [Double]? {
        var predictions = [Double]()
        predictions.reserveCapacity(x.count)
        for row in x {
            guard let value = predict(row: row, coefficients: coefficients) else { return nil }
            predictions.append(value)
        }
        return predictions
    }

    /// Fitted value `row·β` for one observation. `nil` when the lengths differ.
    public static func predict(row: [Double], coefficients: [Double]) -> Double? {
        guard row.count == coefficients.count else { return nil }
        var value = 0.0
        for index in row.indices { value += row[index] * coefficients[index] }
        return value
    }

    /// Residuals `yᵢ − xᵢ·β`. `nil` on any shape mismatch.
    public static func residuals(x: [[Double]], y: [Double], coefficients: [Double]) -> [Double]? {
        guard x.count == y.count, let fitted = predict(x: x, coefficients: coefficients) else { return nil }
        return zip(y, fitted).map { $0 - $1 }
    }
}

/// Row-major flattening of `[[Double]]` with shape validation.
struct DesignMatrix {
    let values: [Double]
    let rowCount: Int
    let columnCount: Int

    /// `nil` for no rows, no columns or ragged rows.
    init?(rows: [[Double]]) {
        guard let columnCount = rows.first?.count, columnCount > 0 else { return nil }
        var values = [Double]()
        values.reserveCapacity(rows.count * columnCount)
        for row in rows {
            guard row.count == columnCount else { return nil }
            values.append(contentsOf: row)
        }
        self.values = values
        self.rowCount = rows.count
        self.columnCount = columnCount
    }

    /// `A·β` for a coefficient vector of length `columnCount`.
    func multiply(_ coefficients: [Double]) -> [Double] {
        var result = [Double](repeating: 0, count: rowCount)
        for row in 0..<rowCount {
            var value = 0.0
            for column in 0..<columnCount { value += values[row * columnCount + column] * coefficients[column] }
            result[row] = value
        }
        return result
    }
}
