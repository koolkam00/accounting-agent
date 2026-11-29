import Core
import Foundation

/// A Form Drift report kept so it does not have to be recomputed every time a workout is opened.
/// HealthKit-derived: device-only, never synced.
public struct CachedDriftReport: Codable, Sendable, Equatable, Identifiable {
    public var report: DriftReport
    /// Version of the drift analysis that produced the report. Entries from another version are stale.
    public var algorithmVersion: Int
    public var cachedAt: Date

    public init(report: DriftReport, algorithmVersion: Int, cachedAt: Date) {
        self.report = report
        self.algorithmVersion = algorithmVersion
        self.cachedAt = cachedAt
    }

    /// The workout's id.
    public var id: UUID { report.workout.id }
    public var workoutID: UUID { report.workout.id }
}

/// Which shoe the runner wore for a HealthKit workout. Keyed by the workout, so it lives with the Health cache.
public struct WorkoutShoeTag: Codable, Sendable, Equatable, Identifiable, Hashable {
    public var workoutID: UUID
    public var shoeID: UUID

    public init(workoutID: UUID, shoeID: UUID) {
        self.workoutID = workoutID
        self.shoeID = shoeID
    }

    public var id: UUID { workoutID }
}

/// Cached samples of one Watch metric (W1–W6) across one workout, as read from HealthKit.
public struct WatchMetricSeries: Codable, Sendable, Equatable, Identifiable {
    public var workoutID: UUID
    public var metric: MetricID
    /// Ascending in time, seconds from workout start.
    public var samples: [TimedSample]

    public init(workoutID: UUID, metric: MetricID, samples: [TimedSample]) {
        self.workoutID = workoutID
        self.metric = metric
        self.samples = samples
    }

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
