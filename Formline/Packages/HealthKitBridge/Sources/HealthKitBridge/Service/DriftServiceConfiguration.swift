import Core
import Foundation

/// Settings of `DriftService`.
public struct DriftServiceConfiguration: Sendable, Equatable {
    /// How far back `recentRuns()` looks, in days.
    public var recentDays: Double
    /// Form Drift settings.
    public var drift: DriftConfiguration
    /// Race-report settings.
    public var race: RaceReportConfiguration
    /// Fresh-vs-Tired settings.
    public var freshVsTired: FreshVsTiredConfiguration
    /// Which earlier runs count as similar for "typical for you".
    public var similarRuns: SimilarRunSelector

    /// Creates a configuration. Defaults: the last 30 days of runs, the spec's drift settings.
    public init(recentDays: Double = 30, drift: DriftConfiguration = DriftConfiguration(), race: RaceReportConfiguration = RaceReportConfiguration(),
                freshVsTired: FreshVsTiredConfiguration = FreshVsTiredConfiguration(), similarRuns: SimilarRunSelector = SimilarRunSelector()) {
        self.recentDays = recentDays
        self.drift = drift
        self.race = race
        self.freshVsTired = freshVsTired
        self.similarRuns = similarRuns
    }
}

/// Why `DriftService` could not answer.
public enum DriftServiceError: Error, Equatable, Sendable {
    /// Health data does not exist on this device (`HealthDataSource.isAvailable` is false).
    case healthDataUnavailable
}
