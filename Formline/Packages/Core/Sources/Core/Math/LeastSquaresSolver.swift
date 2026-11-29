import Foundation

/// Dense linear least squares, the kernel behind `Regression`, Savitzky–Golay and the hinge fit.
///
/// Method: every column is first scaled to unit Euclidean length (so regressors in very different units —
/// an intercept, a speed in m/s, a time in seconds — are judged on equal terms), then the matrix is reduced by
/// Householder QR with column pivoting. QR works on the design matrix itself, so it does not square the
/// condition number the way the normal equations do. Rank is read from the pivoted diagonal of R.
enum LeastSquaresSolver {
    /// A column counts as linearly dependent when, after scaling, less than this fraction of it lies outside the
    /// span of the columns already chosen.
    static let defaultRankTolerance = 1e-10

    /// Minimises `‖A·β − b‖₂`.
    /// - Parameters:
    ///   - matrix: `A` in row-major order, `rows × columns` values.
    ///   - rowWeights: optional non-negative weights `wᵢ`; minimises `Σ wᵢ·(Aβ − b)ᵢ²` (rows are scaled by `√wᵢ`).
    /// - Returns: `β`, or `nil` when the shapes disagree, `rows < columns`, `columns == 0`, any value is non-finite,
    ///   a weight is negative, or `A` is numerically rank-deficient.
    static func solve(matrix: [Double], rows: Int, columns: Int, rhs: [Double], rowWeights: [Double]? = nil,
                      rankTolerance: Double = defaultRankTolerance) -> [Double]? {
        guard columns > 0, rows >= columns, matrix.count == rows * columns, rhs.count == rows,
              matrix.allSatisfy(\.isFinite), rhs.allSatisfy(\.isFinite) else { return nil }
        if let rowWeights {
            guard rowWeights.count == rows, rowWeights.allSatisfy({ $0.isFinite && $0 >= 0 }) else { return nil }
        }

        // Column-major working copy (each Householder step walks down columns), with row weights applied.
        var a = [Double](repeating: 0, count: rows * columns)
        var b = rhs
        for row in 0..<rows {
            let rootWeight = rowWeights.map { $0[row].squareRoot() } ?? 1
            b[row] *= rootWeight
            for column in 0..<columns {
                a[column * rows + row] = matrix[row * columns + column] * rootWeight
            }
        }

        // Equilibrate: unit-length columns. A zero column is rank-deficient by definition.
        var columnScale = [Double](repeating: 1, count: columns)
        for column in 0..<columns {
            var sumOfSquares = 0.0
            for row in 0..<rows {
                let value = a[column * rows + row]
                sumOfSquares += value * value
            }
            let norm = sumOfSquares.squareRoot()
            guard norm > 0, norm.isFinite else { return nil }
            columnScale[column] = norm
            for row in 0..<rows { a[column * rows + row] /= norm }
        }

        var permutation = Array(0..<columns)
        var diagonal = [Double](repeating: 0, count: columns)
        let fullRank: Bool = a.withUnsafeMutableBufferPointer { aBuffer in
            b.withUnsafeMutableBufferPointer { bBuffer in
                guard let aBase = aBuffer.baseAddress, let bBase = bBuffer.baseAddress else { return false }
                for step in 0..<columns {
                    // Pivot: the remaining column with the largest norm below the current row.
                    var pivot = step
                    var pivotNormSquared = -1.0
                    for column in step..<columns {
                        let columnBase = aBase + column * rows
                        var sumOfSquares = 0.0
                        for row in step..<rows { sumOfSquares += columnBase[row] * columnBase[row] }
                        if sumOfSquares > pivotNormSquared {
                            pivotNormSquared = sumOfSquares
                            pivot = column
                        }
                    }
                    if pivot != step {
                        let first = aBase + step * rows
                        let second = aBase + pivot * rows
                        for row in 0..<rows {
                            let saved = first[row]
                            first[row] = second[row]
                            second[row] = saved
                        }
                        permutation.swapAt(step, pivot)
                    }
                    let norm = pivotNormSquared.squareRoot()
                    guard norm > rankTolerance else { return false }

                    // Householder reflector that maps the column's lower part onto `alpha · e₁`.
                    let stepColumn = aBase + step * rows
                    let alpha = stepColumn[step] > 0 ? -norm : norm
                    stepColumn[step] -= alpha
                    var reflectorNormSquared = 0.0
                    for row in step..<rows { reflectorNormSquared += stepColumn[row] * stepColumn[row] }
                    if reflectorNormSquared > 0 {
                        for column in (step + 1)..<columns {
                            let target = aBase + column * rows
                            var projection = 0.0
                            for row in step..<rows { projection += stepColumn[row] * target[row] }
                            let factor = 2 * projection / reflectorNormSquared
                            for row in step..<rows { target[row] -= factor * stepColumn[row] }
                        }
                        var projection = 0.0
                        for row in step..<rows { projection += stepColumn[row] * bBase[row] }
                        let factor = 2 * projection / reflectorNormSquared
                        for row in step..<rows { bBase[row] -= factor * stepColumn[row] }
                    }
                    diagonal[step] = alpha
                }
                return true
            }
        }
        guard fullRank else { return nil }

        // Back-substitution on R (strict upper triangle is stored in `a`, the diagonal in `diagonal`).
        var scaledSolution = [Double](repeating: 0, count: columns)
        for step in stride(from: columns - 1, through: 0, by: -1) {
            var value = b[step]
            for column in (step + 1)..<columns {
                value -= a[column * rows + step] * scaledSolution[column]
            }
            scaledSolution[step] = value / diagonal[step]
        }

        var solution = [Double](repeating: 0, count: columns)
        for step in 0..<columns {
            let original = permutation[step]
            solution[original] = scaledSolution[step] / columnScale[original]
        }
        return solution.allSatisfy(\.isFinite) ? solution : nil
    }
}
