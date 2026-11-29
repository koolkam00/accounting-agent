import Core
import Foundation

/// How per-step values are condensed into the reported number (and what the bootstrap resamples).
enum SummaryStatistic: Sendable, Equatable {
    /// "Median of near-side steps" — the default.
    case median
    /// Arithmetic mean (step length = speed × mean step time).
    case mean
    /// Harmonic mean (cadence = steps ÷ time = the harmonic mean of the per-step cadences).
    case harmonicMean

    func value(of samples: [Double]) -> Double? {
        switch self {
        case .median:
            return Stats.median(samples)
        case .mean:
            return Stats.mean(samples)
        case .harmonicMean:
            guard !samples.isEmpty, samples.allSatisfy({ $0.isFinite && $0 > 0 }) else { return nil }
            let reciprocalMean = samples.reduce(0) { $0 + 1 / $1 } / Double(samples.count)
            return reciprocalMean > 0 ? 1 / reciprocalMean : nil
        }
    }
}
