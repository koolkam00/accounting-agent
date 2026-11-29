import Foundation

/// Descriptive and robust statistics.
///
/// Every function returns `nil` instead of guessing when the answer is undefined: empty input, too few values
/// for the statistic, any non-finite value (NaN / ±∞) in the input, or a result that does not fit in a `Double`
/// (the spread of values near ±1.8e308). Callers therefore never receive NaN or ±∞.
public enum Stats {
    /// Arithmetic mean. `nil` for empty or non-finite input.
    public static func mean(_ values: [Double]) -> Double? {
        guard !values.isEmpty, allFinite(values) else { return nil }
        let count = Double(values.count)
        let sum = values.reduce(0, +)
        if sum.isFinite { return sum / count }
        // The running sum overflowed although every value is finite; the mean itself always fits.
        return values.reduce(0) { $0 + $1 / count }
    }

    /// Median (the 0.5 quantile; mean of the two middle values for an even count).
    public static func median(_ values: [Double]) -> Double? {
        quantile(values, 0.5)
    }

    /// Sample quantile with linear interpolation between order statistics — Hyndman & Fan type 7, the default of
    /// R's `quantile` and NumPy's `percentile`: `h = (n − 1)·q`, result `= x₍⌊h⌋₎ + (h − ⌊h⌋)·(x₍⌊h⌋₊₁₎ − x₍⌊h⌋₎)`.
    /// - Parameter q: probability in `0…1`; anything else returns `nil`.
    public static func quantile(_ values: [Double], _ q: Double) -> Double? {
        guard !values.isEmpty, allFinite(values) else { return nil }
        return quantile(sorted: values.sorted(), q)
    }

    /// Interquartile range, `Q₀.₇₅ − Q₀.₂₅` (type-7 quantiles).
    public static func iqr(_ values: [Double]) -> Double? {
        guard !values.isEmpty, allFinite(values) else { return nil }
        let sorted = values.sorted()
        guard let lower = quantile(sorted: sorted, 0.25), let upper = quantile(sorted: sorted, 0.75) else { return nil }
        let range = upper - lower
        return range.isFinite ? range : nil
    }

    /// Unbiased sample variance (divisor `n − 1`). `nil` for fewer than 2 values.
    public static func variance(_ values: [Double]) -> Double? {
        guard values.count >= 2, let mean = mean(values) else { return nil }
        var sumOfSquares = 0.0
        var sumOfDeviations = 0.0
        for value in values {
            let deviation = value - mean
            sumOfSquares += deviation * deviation
            sumOfDeviations += deviation
        }
        // Second term corrects the rounding error left in `mean` (Numerical Recipes "corrected two-pass").
        let n = Double(values.count)
        let corrected = (sumOfSquares - sumOfDeviations * sumOfDeviations / n) / (n - 1)
        return corrected.isFinite ? max(0, corrected) : nil
    }

    /// Sample standard deviation (divisor `n − 1`). `nil` for fewer than 2 values.
    public static func standardDeviation(_ values: [Double]) -> Double? {
        variance(values).map { $0.squareRoot() }
    }

    /// Sample standard deviation ÷ |mean|, as a fraction (0.05 = 5 %).
    /// `nil` for fewer than 2 values, a mean of exactly 0, or a mean so close to 0 that the ratio overflows.
    public static func coefficientOfVariation(_ values: [Double]) -> Double? {
        guard let mean = mean(values), mean != 0, let deviation = standardDeviation(values) else { return nil }
        let ratio = deviation / abs(mean)
        return ratio.isFinite ? ratio : nil
    }

    /// Median absolute deviation about the median, **unscaled**: `median(|xᵢ − median(x)|)`.
    /// Multiply by `madToSigma` for a robust estimate of a Gaussian standard deviation.
    public static func mad(_ values: [Double]) -> Double? {
        guard let center = median(values) else { return nil }
        return median(values.map { abs($0 - center) })
    }

    /// `1 / Φ⁻¹(0.75)`: scales a MAD to the standard deviation of a normal distribution.
    public static let madToSigma = 1.482602218505602

    /// The central interval that holds a fraction `level` of the values:
    /// `[Q₍(1−level)/2₎, Q₍1−(1−level)/2₎]` with type-7 quantiles.
    /// - Parameter level: in `(0, 1)`, e.g. 0.95; anything else returns `nil`.
    public static func percentileInterval(_ values: [Double], level: Double) -> ValueInterval? {
        guard level > 0, level < 1, !values.isEmpty, allFinite(values) else { return nil }
        let sorted = values.sorted()
        let tail = (1 - level) / 2
        guard let lower = quantile(sorted: sorted, tail), let upper = quantile(sorted: sorted, 1 - tail) else { return nil }
        return ValueInterval(lower: lower, upper: upper)
    }

    // MARK: - Internals

    static func allFinite(_ values: [Double]) -> Bool {
        values.allSatisfy(\.isFinite)
    }

    /// Type-7 quantile of values already sorted ascending.
    static func quantile(sorted: [Double], _ q: Double) -> Double? {
        guard let last = sorted.last, q >= 0, q <= 1 else { return nil }
        let h = Double(sorted.count - 1) * q
        let lowerIndex = Int(h.rounded(.down))
        guard lowerIndex + 1 < sorted.count else { return last }
        let fraction = h - Double(lowerIndex)
        let lower = sorted[lowerIndex]
        let upper = sorted[lowerIndex + 1]
        let step = upper - lower
        if step.isFinite { return lower + fraction * step }
        // `upper − lower` overflowed (huge values of opposite sign); the convex combination cannot.
        return lower * (1 - fraction) + upper * fraction
    }
}
