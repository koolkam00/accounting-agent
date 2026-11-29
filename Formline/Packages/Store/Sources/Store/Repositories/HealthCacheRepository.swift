import Core
import Foundation

/// Cache of what Formline derived from HealthKit (`RecordKind.driftReport`, `.watchMetricCache`, `.workoutShoeTag`).
///
/// Lives in its own store, apart from camera and user-entered data. Device-only: never attached to CloudKit, never
/// offered to sync, excluded from device backups. Everything here can be rebuilt from Health on the same device,
/// except the shoe tags, which only exist here.
public protocol HealthCacheRepository: RecordHolding {
    // Form Drift reports, one per workout.
    /// Stores the report, replacing the one cached for the same workout.
    func saveDriftReport(_ cached: CachedDriftReport) async throws
    /// The report cached for a workout, whatever version produced it; `nil` when none is cached.
    func driftReport(workoutID: UUID) async throws -> CachedDriftReport?
    /// Most recent workout first.
    func driftReports() async throws -> [CachedDriftReport]
    /// Returns false when nothing was cached for the workout.
    @discardableResult
    func deleteDriftReport(workoutID: UUID) async throws -> Bool
    /// Drops reports produced by any other version of the drift analysis. Returns how many were removed.
    @discardableResult
    func deleteDriftReports(notMatchingAlgorithmVersion version: Int) async throws -> Int

    // Workout → shoe tags, one per workout.
    /// Tags the workout with a shoe; `nil` removes the tag.
    func setShoe(_ shoeID: UUID?, forWorkout workoutID: UUID) async throws
    /// The shoe the workout is tagged with; `nil` when it has no tag.
    func shoeID(forWorkout workoutID: UUID) async throws -> UUID?
    /// Ordered by workout id.
    func workoutShoeTags() async throws -> [WorkoutShoeTag]
    /// Removes every tag that names the shoe (call when a shoe is deleted). Returns how many were removed.
    @discardableResult
    func removeShoeTags(forShoe shoeID: UUID) async throws -> Int

    // Cached Watch metric series, one per workout and metric.
    /// Stores the series, replacing the one cached for the same workout and metric.
    func saveWatchMetricSeries(_ series: WatchMetricSeries) async throws
    /// The series cached for a workout and metric; `nil` when none is cached.
    func watchMetricSeries(workoutID: UUID, metric: MetricID) async throws -> WatchMetricSeries?
    /// Ordered by workout id, then metric.
    func allWatchMetricSeries() async throws -> [WatchMetricSeries]
    /// Removes every cached series of the workout. Returns how many were removed.
    @discardableResult
    func deleteWatchMetricSeries(workoutID: UUID) async throws -> Int
}

extension HealthCacheRepository {
    /// HealthKit-derived records are held by the `.healthCache` repository.
    public static var repositoryKind: RepositoryKind { .healthCache }

    /// The cached report for a workout, but only when it came from the current drift analysis.
    public func driftReport(workoutID: UUID, algorithmVersion: Int) async throws -> DriftReport? {
        guard let cached = try await driftReport(workoutID: workoutID), cached.algorithmVersion == algorithmVersion else { return nil }
        return cached.report
    }

    /// The workout with `shoeID` filled in from its tag.
    public func applyingShoeTag(to workout: WorkoutSummary) async throws -> WorkoutSummary {
        var tagged = workout
        tagged.shoeID = try await shoeID(forWorkout: workout.id)
        return tagged
    }
}
