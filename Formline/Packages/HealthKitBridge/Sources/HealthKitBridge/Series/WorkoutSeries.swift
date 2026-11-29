import Core
import Foundation

/// Everything read for one workout: the Watch series by metric, and the grade series from the route.
/// HealthKit-derived, so it is never synced; it is re-read per device.
public struct WorkoutSeries: Sendable, Equatable {
    /// Samples by metric in canonical units, ascending in time (seconds from workout start).
    /// `.watchSpeed` is the regressor of the drift model; a metric that was not recorded is absent or empty.
    public var samples: [MetricID: [TimedSample]]
    /// Grade as a fraction (0.02 = 2 % uphill); empty when the workout has no route.
    public var grade: [TimedSample]

    /// Creates a series set.
    public init(samples: [MetricID: [TimedSample]] = [:], grade: [TimedSample] = []) {
        self.samples = samples
        self.grade = grade
    }

    /// Samples of one metric; empty when it was not recorded.
    public func samples(for metric: MetricID) -> [TimedSample] {
        samples[metric] ?? []
    }

    /// Running speed in m/s (W5).
    public var speed: [TimedSample] { samples(for: .watchSpeed) }

    /// True when the workout has a route to take grade from.
    public var hasRoute: Bool { !grade.isEmpty }
}
