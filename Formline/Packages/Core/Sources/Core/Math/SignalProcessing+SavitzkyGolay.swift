import Foundation

extension SignalProcessing {
    /// True when `savitzkyGolay` will actually filter a series of `count` samples with these settings (otherwise
    /// it returns its documented fallback). Lets a caller tell "smoothed" from "passed through".
    public static func savitzkyGolayIsApplicable(count: Int, window: Int, polynomialOrder: Int, derivative: Int = 0,
                                                 sampleSpacing: Double = 1) -> Bool {
        window >= 1 && window % 2 == 1 && polynomialOrder >= 0 && window > polynomialOrder && derivative >= 0
            && (derivative == 0 || (sampleSpacing.isFinite && sampleSpacing > 0)) && count >= window
    }

    /// Savitzky–Golay smoothing or differentiation: at every sample, a polynomial of degree `polynomialOrder` is
    /// fitted by least squares to the `window` samples centred on it, and the polynomial's value (or its
    /// `derivative`-th derivative) at that sample is the output. Being symmetric, the filter has no phase shift,
    /// which is why gait events use it (spec §4.6).
    ///
    /// **Edges** follow `scipy.signal.savgol_filter(..., mode="interp")`: the first `window/2` outputs are read
    /// off the polynomial fitted to the FIRST full window, the last `window/2` off the polynomial fitted to the
    /// LAST full window. Nothing is padded or invented.
    ///
    /// A polynomial of degree ≤ `polynomialOrder` is reproduced exactly, edges included, and so are its derivatives.
    ///
    /// - Parameters:
    ///   - window: number of samples per fit; odd and greater than `polynomialOrder`.
    ///   - derivative: 0 = smooth, 1 = first derivative, 2 = second (any order ≥ 0 works; orders above
    ///     `polynomialOrder` are identically 0).
    ///   - sampleSpacing: time between samples; derivatives are divided by `sampleSpacing^derivative`
    ///     (ignored when `derivative == 0`).
    /// - Returns: `x.count` values. **Fallback:** when the settings cannot be applied — `window` even or not
    ///   positive, `window ≤ polynomialOrder`, negative `polynomialOrder` or `derivative`, fewer samples than
    ///   `window`, a non-finite sample, (for derivatives) a `sampleSpacing` that is not a positive finite number, or
    ///   a result that overflows (samples near 1e308, or a spacing so small that the derivative does not fit) —
    ///   the input is returned unchanged for `derivative == 0` and zeros are returned for any other `derivative`.
    ///   Check `savitzkyGolayIsApplicable` first if the difference matters.
    public static func savitzkyGolay(_ x: [Double], window: Int, polynomialOrder: Int, derivative: Int = 0, sampleSpacing: Double = 1) -> [Double] {
        let fallback = derivative == 0 ? x : [Double](repeating: 0, count: x.count)
        guard savitzkyGolayIsApplicable(count: x.count, window: window, polynomialOrder: polynomialOrder,
                                        derivative: derivative, sampleSpacing: sampleSpacing),
              x.allSatisfy(\.isFinite) else { return fallback }
        guard derivative <= polynomialOrder else { return [Double](repeating: 0, count: x.count) }
        let half = window / 2
        guard let fit = savitzkyGolayFitMatrix(window: window, polynomialOrder: polynomialOrder) else { return fallback }

        // Abscissae are scaled to u = (i − half)/unit ∈ [−1, 1] to keep the fit well conditioned.
        let unit = Double(max(half, 1))
        var derivativeScale = 1.0       // (unit · sampleSpacing)^derivative; the spacing is not consulted for smoothing
        for _ in 0..<derivative { derivativeScale *= unit * sampleSpacing }
        // Weights that turn one window of samples into the d-th derivative of its fitted polynomial at offset `position`.
        func weights(atWindowIndex position: Int) -> [Double] {
            let u = Double(position - half) / unit
            var result = [Double](repeating: 0, count: window)
            var power = 1.0     // u^(degree − derivative)
            for degree in derivative...polynomialOrder {
                var falling = 1.0   // degree·(degree − 1)···(degree − derivative + 1)
                for step in 0..<derivative { falling *= Double(degree - step) }
                let factor = falling * power / derivativeScale
                for sample in 0..<window { result[sample] += factor * fit[degree * window + sample] }
                power *= u
            }
            return result
        }

        var output = [Double](repeating: 0, count: x.count)
        let centre = weights(atWindowIndex: half)
        for index in half..<(x.count - half) {
            var value = 0.0
            for sample in 0..<window { value += centre[sample] * x[index - half + sample] }
            output[index] = value
        }
        let lastWindowStart = x.count - window
        for position in 0..<half {
            let leading = weights(atWindowIndex: position)
            let trailing = weights(atWindowIndex: half + 1 + position)
            var leadingValue = 0.0
            var trailingValue = 0.0
            for sample in 0..<window {
                leadingValue += leading[sample] * x[sample]
                trailingValue += trailing[sample] * x[lastWindowStart + sample]
            }
            output[position] = leadingValue
            output[x.count - half + position] = trailingValue
        }
        return output.allSatisfy(\.isFinite) ? output : fallback
    }

    /// The `(polynomialOrder + 1) × window` matrix (row-major) that maps a window of samples to the
    /// least-squares polynomial coefficients in the scaled abscissa `u`: the pseudo-inverse of the Vandermonde matrix.
    static func savitzkyGolayFitMatrix(window: Int, polynomialOrder: Int) -> [Double]? {
        let half = window / 2
        let unit = Double(max(half, 1))
        let columns = polynomialOrder + 1
        var vandermonde = [Double](repeating: 0, count: window * columns)
        for sample in 0..<window {
            let u = Double(sample - half) / unit
            var power = 1.0
            for degree in 0..<columns {
                vandermonde[sample * columns + degree] = power
                power *= u
            }
        }
        var fit = [Double](repeating: 0, count: columns * window)
        var unitVector = [Double](repeating: 0, count: window)
        for sample in 0..<window {
            unitVector[sample] = 1
            guard let coefficients = LeastSquaresSolver.solve(matrix: vandermonde, rows: window, columns: columns, rhs: unitVector) else { return nil }
            unitVector[sample] = 0
            for degree in 0..<columns { fit[degree * window + sample] = coefficients[degree] }
        }
        return fit
    }
}
