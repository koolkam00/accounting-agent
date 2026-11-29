import Core
import Foundation

/// The runner's own rolling bands (spec §4.1 "Personal baseline"). Present for a metric only once at least three
/// comparable sessions measured it with medium confidence or better.
public struct PersonalBaseline: Codable, Sendable, Equatable {
    /// One metric's rolling band and the numbers behind it.
    public struct Entry: Codable, Sendable, Equatable {
        /// median ± 1.5 × IQR of the sessions used (never narrower than ± the metric's MDC when one is known).
        public var band: ValueInterval
        public var median: Double
        public var iqr: Double
        /// Sessions that went into the band (3…6).
        public var sessionCount: Int

        public init(band: ValueInterval, median: Double, iqr: Double, sessionCount: Int) {
            self.band = band
            self.median = median
            self.iqr = iqr
            self.sessionCount = sessionCount
        }
    }

    /// Sessions in the history that are comparable with the current clip.
    public var comparableSessionCount: Int
    /// Metrics for which the rule is met. Others keep their population band.
    public var entries: [MetricID: Entry]

    public init(comparableSessionCount: Int = 0, entries: [MetricID: Entry] = [:]) {
        self.comparableSessionCount = comparableSessionCount
        self.entries = entries
    }

    /// No personal band for any metric.
    public static let empty = PersonalBaseline()

    public var isEmpty: Bool { entries.isEmpty }

    /// The runner's band for a metric; `nil` until the rule is met for that metric.
    public func band(for metric: MetricID) -> ValueInterval? {
        entries[metric]?.band
    }
}
