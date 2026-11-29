#if canImport(SwiftData)
import Foundation
import SwiftData

// Entities of the HEALTH store: the HealthKit-derived cache. Device-only. This store has its own file and its own
// `ModelContainer`, created with `cloudKitDatabase: .none`, and is kept out of device backups.

/// One cached Form Drift report. `payload` is the JSON-encoded `CachedDriftReport`.
@Model
final class DriftReportEntity {
    @Attribute(.unique) var workoutID: UUID
    var workoutStart: Date
    var algorithmVersion: Int
    var payload: Data

    init(workoutID: UUID, workoutStart: Date, algorithmVersion: Int, payload: Data) {
        self.workoutID = workoutID
        self.workoutStart = workoutStart
        self.algorithmVersion = algorithmVersion
        self.payload = payload
    }
}

/// The shoe worn for one HealthKit workout.
@Model
final class WorkoutShoeTagEntity {
    @Attribute(.unique) var workoutID: UUID
    var shoeID: UUID

    init(workoutID: UUID, shoeID: UUID) {
        self.workoutID = workoutID
        self.shoeID = shoeID
    }
}

/// Cached samples of one Watch metric across one workout. `payload` is the JSON-encoded `WatchMetricSeries`.
@Model
final class WatchMetricSeriesEntity {
    /// `WatchMetricSeries.key(workoutID:metric:)`.
    @Attribute(.unique) var seriesKey: String
    var workoutID: UUID
    var metricRaw: String
    var payload: Data

    init(seriesKey: String, workoutID: UUID, metricRaw: String, payload: Data) {
        self.seriesKey = seriesKey
        self.workoutID = workoutID
        self.metricRaw = metricRaw
        self.payload = payload
    }
}
#endif
