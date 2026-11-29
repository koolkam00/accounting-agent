import Core
import Foundation

/// A Form Drift report kept so it does not have to be recomputed every time a workout is opened.
/// HealthKit-derived: device-only, never synced.
public struct CachedDriftReport: Codable, Sendable, Equatable, Identifiable {
    /// The report as the drift analysis produced it.
    public var report: DriftReport
    /// Version of the drift analysis that produced the report. Entries from another version are stale.
    public var algorithmVersion: Int
    /// When the report was computed and cached.
    public var cachedAt: Date

    /// Wraps a report with the version that produced it and the time it was cached.
    public init(report: DriftReport, algorithmVersion: Int, cachedAt: Date) {
        self.report = report
        self.algorithmVersion = algorithmVersion
        self.cachedAt = cachedAt
    }

    /// The workout's id.
    public var id: UUID { report.workout.id }
    /// The workout the report is about; there is one cached report per workout.
    public var workoutID: UUID { report.workout.id }
}

/// Which shoe the runner wore for a HealthKit workout. Keyed by the workout, so it lives with the Health cache.
public struct WorkoutShoeTag: Codable, Sendable, Equatable, Identifiable, Hashable {
    /// The HealthKit workout.
    public var workoutID: UUID
    /// The shoe worn; an id that no longer names a stored shoe means "no shoe".
    public var shoeID: UUID

    /// Tags a workout with a shoe.
    public init(workoutID: UUID, shoeID: UUID) {
        self.workoutID = workoutID
        self.shoeID = shoeID
    }

    /// The workout id: a workout has at most one tag.
    public var id: UUID { workoutID }
}

/// Cached samples of one Watch metric (W1–W6) across one workout, as read from HealthKit.
public struct WatchMetricSeries: Codable, Sendable, Equatable, Identifiable {
    /// The HealthKit workout the samples belong to.
    public var workoutID: UUID
    /// Which Watch metric the samples measure.
    public var metric: MetricID
    /// Ascending in time, seconds from workout start.
    public var samples: [TimedSample]

    /// Creates a series; `samples` are expected in ascending time order.
    public init(workoutID: UUID, metric: MetricID, samples: [TimedSample]) {
        self.workoutID = workoutID
        self.metric = metric
        self.samples = samples
    }

    /// The storage key, `key(workoutID:metric:)`.
    public var id: String { Self.key(workoutID: workoutID, metric: metric) }

    /// Storage key: one series per workout and metric.
    public static func key(workoutID: UUID, metric: MetricID) -> String {
        "\(workoutID.uuidString)|\(metric.rawValue)"
    }

    /// Ordered by workout, then metric.
    public static func isOrderedBefore(_ lhs: WatchMetricSeries, _ rhs: WatchMetricSeries) -> Bool {
        lhs.id < rhs.id
    }
}
