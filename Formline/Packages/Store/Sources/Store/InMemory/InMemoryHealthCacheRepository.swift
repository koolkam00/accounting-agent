import Core
import Foundation

/// `HealthCacheRepository` that keeps everything in memory.
public actor InMemoryHealthCacheRepository: HealthCacheRepository {
    private var reports: [UUID: CachedDriftReport] = [:]
    private var shoeByWorkout: [UUID: UUID] = [:]
    private var series: [String: WatchMetricSeries] = [:]

    /// Starts empty.
    public init() {}

    // MARK: Drift reports

    public func saveDriftReport(_ cached: CachedDriftReport) {
        reports[cached.workoutID] = cached
    }

    public func driftReport(workoutID: UUID) -> CachedDriftReport? {
        reports[workoutID]
    }

    public func driftReports() -> [CachedDriftReport] {
        reports.values.sorted(by: RecordOrdering.driftReports)
    }

    @discardableResult
    public func deleteDriftReport(workoutID: UUID) -> Bool {
        reports.removeValue(forKey: workoutID) != nil
    }

    @discardableResult
    public func deleteDriftReports(notMatchingAlgorithmVersion version: Int) -> Int {
        let stale = reports.values.filter { $0.algorithmVersion != version }.map(\.workoutID)
        for workoutID in stale { reports.removeValue(forKey: workoutID) }
        return stale.count
    }

    // MARK: Workout → shoe tags

    public func setShoe(_ shoeID: UUID?, forWorkout workoutID: UUID) {
        shoeByWorkout[workoutID] = shoeID
    }

    public func shoeID(forWorkout workoutID: UUID) -> UUID? {
        shoeByWorkout[workoutID]
    }

    public func workoutShoeTags() -> [WorkoutShoeTag] {
        shoeByWorkout.map { WorkoutShoeTag(workoutID: $0.key, shoeID: $0.value) }.sorted(by: RecordOrdering.workoutShoeTags)
    }

    @discardableResult
    public func removeShoeTags(forShoe shoeID: UUID) -> Int {
        let tagged = shoeByWorkout.filter { $0.value == shoeID }.map(\.key)
        for workoutID in tagged { shoeByWorkout.removeValue(forKey: workoutID) }
        return tagged.count
    }

    // MARK: Watch metric series

    public func saveWatchMetricSeries(_ series: WatchMetricSeries) {
        self.series[series.id] = series
    }

    public func watchMetricSeries(workoutID: UUID, metric: MetricID) -> WatchMetricSeries? {
        series[WatchMetricSeries.key(workoutID: workoutID, metric: metric)]
    }

    public func allWatchMetricSeries() -> [WatchMetricSeries] {
        series.values.sorted(by: WatchMetricSeries.isOrderedBefore)
    }

    @discardableResult
    public func deleteWatchMetricSeries(workoutID: UUID) -> Int {
        let keys = series.values.filter { $0.workoutID == workoutID }.map(\.id)
        for key in keys { series.removeValue(forKey: key) }
        return keys.count
    }

    // MARK: RecordHolding

    public func recordCounts() -> [RecordKind: Int] {
        [.driftReport: reports.count, .workoutShoeTag: shoeByWorkout.count, .watchMetricCache: series.count]
    }

    public func deleteAll() {
        reports.removeAll()
        shoeByWorkout.removeAll()
        series.removeAll()
    }
}
