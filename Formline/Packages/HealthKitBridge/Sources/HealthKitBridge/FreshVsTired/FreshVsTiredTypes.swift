import Core
import Foundation

/// Settings of the Fresh-vs-Tired comparison.
public struct FreshVsTiredConfiguration: Sendable, Equatable {
    /// Share of the workout at each end that is compared: 0.25 = the first quarter against the last quarter.
    public var windowFraction: Double
    /// Seconds at the very start that are left out of the fresh window: the Watch's readings (heart rate above
    /// all) are still settling there.
    public var leadInSeconds: TimeInterval
    /// Each window needs at least this many observations.
    public var minimumSamplesPerWindow: Int

    /// Creates a configuration. Defaults: first quarter vs last quarter, 2 min lead-in, 20 observations per window.
    public init(windowFraction: Double = 0.25, leadInSeconds: TimeInterval = 120, minimumSamplesPerWindow: Int = 20) {
        self.windowFraction = windowFraction
        self.leadInSeconds = leadInSeconds
        self.minimumSamplesPerWindow = minimumSamplesPerWindow
    }
}

/// One Watch metric early in a run against the same metric late in it, at the same pace (and grade).
/// HealthKit-derived: never synced.
public struct FreshVsTiredComparison: Codable, Sendable, Equatable, Identifiable {
    /// The metric compared.
    public var metric: MetricID
    /// Level in the fresh window at `referenceSpeed`, canonical unit. `nil` when unavailable.
    public var freshValue: Double?
    /// Level in the tired window at the same speed (and grade).
    public var tiredValue: Double?
    /// `tiredValue − freshValue`: the pace-adjusted change.
    public var difference: Double?
    /// Block-bootstrap 95 % interval of `difference`.
    public var interval95: ValueInterval?
    /// The speed both values are stated at: the median speed of the two windows, m/s.
    public var referenceSpeed: Double?
    /// Observations in the fresh window.
    public var freshSampleCount: Int
    /// Observations in the tired window.
    public var tiredSampleCount: Int
    /// Why there is no comparison, when there is none.
    public var unavailableReason: DriftUnavailableReason?
    /// True when grade was available and adjusted for.
    public var gradeAdjusted: Bool

    /// Creates a comparison.
    public init(metric: MetricID, freshValue: Double? = nil, tiredValue: Double? = nil, difference: Double? = nil,
                interval95: ValueInterval? = nil, referenceSpeed: Double? = nil, freshSampleCount: Int = 0, tiredSampleCount: Int = 0,
                unavailableReason: DriftUnavailableReason? = nil, gradeAdjusted: Bool = false) {
        self.metric = metric
        self.freshValue = freshValue
        self.tiredValue = tiredValue
        self.difference = difference
        self.interval95 = interval95
        self.referenceSpeed = referenceSpeed
        self.freshSampleCount = freshSampleCount
        self.tiredSampleCount = tiredSampleCount
        self.unavailableReason = unavailableReason
        self.gradeAdjusted = gradeAdjusted
    }

    /// The metric.
    public var id: MetricID { metric }
    /// True when there is a number to show.
    public var isAvailable: Bool { difference != nil && unavailableReason == nil }
    /// True when the 95 % interval excludes zero.
    public var isDistinguishableFromZero: Bool {
        guard let interval95 else { return false }
        return !(interval95.lower <= 0 && interval95.upper >= 0)
    }
}

/// Fresh-vs-Tired for one workout.
public struct FreshVsTiredReport: Codable, Sendable, Equatable, Identifiable {
    /// The workout.
    public var workout: WorkoutSummary
    /// Start of the fresh window, seconds from workout start.
    public var freshStartSeconds: TimeInterval
    /// End of the fresh window.
    public var freshEndSeconds: TimeInterval
    /// Start of the tired window; it runs to the end of the workout.
    public var tiredStartSeconds: TimeInterval
    /// One comparison per metric.
    public var comparisons: [FreshVsTiredComparison]

    /// Creates a report.
    public init(workout: WorkoutSummary, freshStartSeconds: TimeInterval, freshEndSeconds: TimeInterval, tiredStartSeconds: TimeInterval,
                comparisons: [FreshVsTiredComparison]) {
        self.workout = workout
        self.freshStartSeconds = freshStartSeconds
        self.freshEndSeconds = freshEndSeconds
        self.tiredStartSeconds = tiredStartSeconds
        self.comparisons = comparisons
    }

    /// The workout's id.
    public var id: UUID { workout.id }
    /// The comparison for one metric.
    public func comparison(for metric: MetricID) -> FreshVsTiredComparison? { comparisons.first { $0.metric == metric } }
}
