import Foundation

/// Dense linear least squares, the kernel behind `Regression`, Savitzky–Golay and the Huber fit.
///
/// Method: every column is first scaled to unit Euclidean length (so regressors in very different units —
/// an intercept, a speed in m/s, a time in seconds — are judged on equal terms), then the matrix is reduced by
/// Householder QR with column pivoting. QR works on the design matrix itself, so it does not square the
/// condition number the way the normal equations do. Rank is read from the pivoted diagonal of R.
///
/// The working copies live in two manually managed buffers that never leave `solve` (freed by `defer`): the
/// bootstrap calls this thousands of times and array bookkeeping would dominate the run time.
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
        guard columns > 0, rows >= columns, matrix.count == rows * columns, rhs.count == rows else { return nil }
        if let rowWeights, rowWeights.count != rows { return nil }

        // Column-major working copy of A (each Householder step walks down columns) and a copy of b.
        let a = UnsafeMutablePointer<Double>.allocate(capacity: rows * columns)
        let b = UnsafeMutablePointer<Double>.allocate(capacity: rows)
        defer {
            a.deallocate()
            b.deallocate()
        }

        // Copy with row weights applied, rejecting non-finite values and negative weights on the way.
        let copied: Bool = matrix.withUnsafeBufferPointer { source in
            for row in 0..<rows {
                var rootWeight = 1.0
                if let rowWeights {
                    let weight = rowWeights[row]
                    guard weight.isFinite, weight >= 0 else { return false }
                    rootWeight = weight.squareRoot()
                }
                let target = rhs[row]
                guard target.isFinite else { return false }
                b[row] = target * rootWeight
                let rowStart = row * columns
                for column in 0..<columns {
                    let value = source[rowStart + column]
                    guard value.isFinite else { return false }
                    a[column * rows + row] = value * rootWeight
                }
            }
            return true
        }
        guard copied else { return nil }

        // Equilibrate: unit-length columns. A zero column is rank-deficient by definition.
        var columnScale = [Double](repeating: 1, count: columns)
        for column in 0..<columns {
            let columnBase = a + column * rows
            var sumOfSquares = 0.0
            for row in 0..<rows { sumOfSquares += columnBase[row] * columnBase[row] }
            let norm = sumOfSquares.squareRoot()
            guard norm > 0, norm.isFinite else { return nil }
            columnScale[column] = norm
            for row in 0..<rows { columnBase[row] /= norm }
        }

        var permutation = Array(0..<columns)
        var diagonal = [Double](repeating: 0, count: columns)
        for step in 0..<columns {
            // Pivot: the remaining column with the largest norm below the current row.
            var pivot = step
            var pivotNormSquared = -1.0
            for column in step..<columns {
                let columnBase = a + column * rows
                var sumOfSquares = 0.0
                for row in step..<rows { sumOfSquares += columnBase[row] * columnBase[row] }
                if sumOfSquares > pivotNormSquared {
                    pivotNormSquared = sumOfSquares
                    pivot = column
                }
            }
            if pivot != step {
                let first = a + step * rows
                let second = a + pivot * rows
                for row in 0..<rows {
                    let saved = first[row]
                    first[row] = second[row]
                    second[row] = saved
                }
                permutation.swapAt(step, pivot)
            }
            let norm = pivotNormSquared.squareRoot()
            guard norm > rankTolerance else { return nil }

            // Householder reflector that maps the column's lower part onto `alpha · e₁`.
            let stepColumn = a + step * rows
            let alpha = stepColumn[step] > 0 ? -norm : norm
            stepColumn[step] -= alpha
            var reflectorNormSquared = 0.0
            for row in step..<rows { reflectorNormSquared += stepColumn[row] * stepColumn[row] }
            if reflectorNormSquared > 0 {
                for column in (step + 1)..<columns {
                    let target = a + column * rows
                    var projection = 0.0
                    for row in step..<rows { projection += stepColumn[row] * target[row] }
                    let factor = 2 * projection / reflectorNormSquared
                    for row in step..<rows { target[row] -= factor * stepColumn[row] }
                }
                var projection = 0.0
                for row in step..<rows { projection += stepColumn[row] * b[row] }
                let factor = 2 * projection / reflectorNormSquared
                for row in step..<rows { b[row] -= factor * stepColumn[row] }
            }
            diagonal[step] = alpha
        }

        // Back-substitution on R (its strict upper triangle is stored in `a`, its diagonal in `diagonal`).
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
