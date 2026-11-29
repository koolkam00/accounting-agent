import Foundation

/// Extremes and averages of a continuous function of time, to well below any measurement tolerance.
/// Ground truth is measured on the continuous model with these, never on frame samples.
enum ContinuousSearch {
    /// Maximum of `function` over a closed interval: a uniform scan to bracket the best sample, then a
    /// golden-section refinement inside the bracket (exact for a single smooth peak between samples).
    static func maximum(over interval: ClosedRange<Double>, samples: Int, _ function: (Double) -> Double) -> (time: Double, value: Double) {
        let count = max(2, samples)
        let step = (interval.upperBound - interval.lowerBound) / Double(count)
        guard step > 0 else { return (interval.lowerBound, function(interval.lowerBound)) }
        var bestIndex = 0
        var bestValue = -Double.infinity
        for index in 0...count {
            let value = function(interval.lowerBound + Double(index) * step)
            if value > bestValue {
                bestValue = value
                bestIndex = index
            }
        }
        var low = interval.lowerBound + Double(max(0, bestIndex - 1)) * step
        var high = interval.lowerBound + Double(min(count, bestIndex + 1)) * step
        let ratio = (5.0.squareRoot() - 1) / 2
        var inner = high - ratio * (high - low)
        var outer = low + ratio * (high - low)
        var innerValue = function(inner)
        var outerValue = function(outer)
        for _ in 0..<60 where high - low > 1e-12 {
            if innerValue < outerValue {
                low = inner
                inner = outer
                innerValue = outerValue
                outer = low + ratio * (high - low)
                outerValue = function(outer)
            } else {
                high = outer
                outer = inner
                outerValue = innerValue
                inner = high - ratio * (high - low)
                innerValue = function(inner)
            }
        }
        let time = (low + high) / 2
        let refined = function(time)
        return refined >= bestValue ? (time, refined) : (interval.lowerBound + Double(bestIndex) * step, bestValue)
    }

    static func minimum(over interval: ClosedRange<Double>, samples: Int, _ function: (Double) -> Double) -> (time: Double, value: Double) {
        let result = maximum(over: interval, samples: samples) { -function($0) }
        return (result.time, -result.value)
    }

    /// Time average of `function` over the interval by composite Simpson's rule (`intervals` is rounded up to even).
    static func mean(over interval: ClosedRange<Double>, intervals: Int, _ function: (Double) -> Double) -> Double {
        let width = interval.upperBound - interval.lowerBound
        guard width > 0 else { return function(interval.lowerBound) }
        let count = max(2, intervals + intervals % 2)
        let step = width / Double(count)
        var sum = function(interval.lowerBound) + function(interval.upperBound)
        for index in 1..<count {
            sum += function(interval.lowerBound + Double(index) * step) * (index % 2 == 0 ? 2 : 4)
        }
        return sum * step / 3 / width
    }
}
