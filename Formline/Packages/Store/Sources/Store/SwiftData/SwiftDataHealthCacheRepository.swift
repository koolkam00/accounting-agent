#if canImport(SwiftData)
import Core
import Foundation
import SwiftData

/// `HealthCacheRepository` on the HEALTH SwiftData store. Must be created with the health container only:
/// its entities are not part of any other store's schema.
@ModelActor
actor SwiftDataHealthCacheRepository: HealthCacheRepository {
    private let log = Log(category: "Store.HealthCache")

    // MARK: Drift reports

    func saveDriftReport(_ cached: CachedDriftReport) throws {
        let payload = try PayloadCoding.encode(cached)
        if let existing = try reportEntity(workoutID: cached.workoutID) {
            existing.workoutStart = cached.report.workout.start
            existing.algorithmVersion = cached.algorithmVersion
            existing.payload = payload
        } else {
            modelContext.insert(DriftReportEntity(workoutID: cached.workoutID, workoutStart: cached.report.workout.start,
                                                  algorithmVersion: cached.algorithmVersion, payload: payload))
        }
        try modelContext.saveOrRollBack()
    }

    func driftReport(workoutID: UUID) throws -> CachedDriftReport? {
        try reportEntity(workoutID: workoutID).map { try Self.report(from: $0) }
    }

    func driftReports() throws -> [CachedDriftReport] {
        let descriptor = FetchDescriptor<DriftReportEntity>(sortBy: [SortDescriptor(\DriftReportEntity.workoutStart, order: .reverse)])
        var reports: [CachedDriftReport] = []
        for entity in try modelContext.fetch(descriptor) {
            do {
                reports.append(try Self.report(from: entity))
            } catch {
                log.error("Skipped a cached drift report that could not be decoded")
            }
        }
        return reports.sorted(by: RecordOrdering.driftReports)
    }

    @discardableResult
    func deleteDriftReport(workoutID: UUID) throws -> Bool {
        guard let existing = try reportEntity(workoutID: workoutID) else { return false }
        modelContext.delete(existing)
        try modelContext.saveOrRollBack()
        return true
    }

    @discardableResult
    func deleteDriftReports(notMatchingAlgorithmVersion version: Int) throws -> Int {
        let stale = try modelContext.fetch(FetchDescriptor<DriftReportEntity>(predicate: #Predicate<DriftReportEntity> { $0.algorithmVersion != version }))
        for entity in stale {
            modelContext.delete(entity)
        }
        try modelContext.saveOrRollBack()
        return stale.count
    }

    // MARK: Workout → shoe tags

    func setShoe(_ shoeID: UUID?, forWorkout workoutID: UUID) throws {
        let existing = try tagEntity(workoutID: workoutID)
        if let shoeID {
            if let existing {
                existing.shoeID = shoeID
            } else {
                modelContext.insert(WorkoutShoeTagEntity(workoutID: workoutID, shoeID: shoeID))
            }
        } else if let existing {
            modelContext.delete(existing)
        }
        try modelContext.saveOrRollBack()
    }

    func shoeID(forWorkout workoutID: UUID) throws -> UUID? {
        try tagEntity(workoutID: workoutID)?.shoeID
    }

    func workoutShoeTags() throws -> [WorkoutShoeTag] {
        try modelContext.fetch(FetchDescriptor<WorkoutShoeTagEntity>())
            .map { WorkoutShoeTag(workoutID: $0.workoutID, shoeID: $0.shoeID) }
            .sorted(by: RecordOrdering.workoutShoeTags)
    }

    @discardableResult
    func removeShoeTags(forShoe shoeID: UUID) throws -> Int {
        let tagged = try modelContext.fetch(FetchDescriptor<WorkoutShoeTagEntity>(predicate: #Predicate<WorkoutShoeTagEntity> { $0.shoeID == shoeID }))
        for entity in tagged {
            modelContext.delete(entity)
        }
        try modelContext.saveOrRollBack()
        return tagged.count
    }

    // MARK: Watch metric series

    func saveWatchMetricSeries(_ series: WatchMetricSeries) throws {
        let payload = try PayloadCoding.encode(series)
        if let existing = try seriesEntity(key: series.id) {
            existing.payload = payload
        } else {
            modelContext.insert(WatchMetricSeriesEntity(seriesKey: series.id, workoutID: series.workoutID,
                                                        metricRaw: series.metric.rawValue, payload: payload))
        }
        try modelContext.saveOrRollBack()
    }

    func watchMetricSeries(workoutID: UUID, metric: MetricID) throws -> WatchMetricSeries? {
        try seriesEntity(key: WatchMetricSeries.key(workoutID: workoutID, metric: metric)).map { try Self.series(from: $0) }
    }

    func allWatchMetricSeries() throws -> [WatchMetricSeries] {
        var all: [WatchMetricSeries] = []
        for entity in try modelContext.fetch(FetchDescriptor<WatchMetricSeriesEntity>()) {
            do {
                all.append(try Self.series(from: entity))
            } catch {
                log.error("Skipped a cached Watch series that could not be decoded")
            }
        }
        return all.sorted(by: WatchMetricSeries.isOrderedBefore)
    }

    @discardableResult
    func deleteWatchMetricSeries(workoutID: UUID) throws -> Int {
        let cached = try modelContext.fetch(FetchDescriptor<WatchMetricSeriesEntity>(predicate: #Predicate<WatchMetricSeriesEntity> { $0.workoutID == workoutID }))
        for entity in cached {
            modelContext.delete(entity)
        }
        try modelContext.saveOrRollBack()
        return cached.count
    }

    // MARK: RecordHolding

    func recordCounts() throws -> [RecordKind: Int] {
        [
            .driftReport: try modelContext.fetchCount(FetchDescriptor<DriftReportEntity>()),
            .workoutShoeTag: try modelContext.fetchCount(FetchDescriptor<WorkoutShoeTagEntity>()),
            .watchMetricCache: try modelContext.fetchCount(FetchDescriptor<WatchMetricSeriesEntity>()),
        ]
    }

    func deleteAll() throws {
        for entity in try modelContext.fetch(FetchDescriptor<DriftReportEntity>()) {
            modelContext.delete(entity)
        }
        for entity in try modelContext.fetch(FetchDescriptor<WorkoutShoeTagEntity>()) {
            modelContext.delete(entity)
        }
        for entity in try modelContext.fetch(FetchDescriptor<WatchMetricSeriesEntity>()) {
            modelContext.delete(entity)
        }
        try modelContext.saveOrRollBack()
    }

    // MARK: Lookups

    private func reportEntity(workoutID: UUID) throws -> DriftReportEntity? {
        var descriptor = FetchDescriptor<DriftReportEntity>(predicate: #Predicate<DriftReportEntity> { $0.workoutID == workoutID })
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }

    private func tagEntity(workoutID: UUID) throws -> WorkoutShoeTagEntity? {
        var descriptor = FetchDescriptor<WorkoutShoeTagEntity>(predicate: #Predicate<WorkoutShoeTagEntity> { $0.workoutID == workoutID })
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }

    private func seriesEntity(key: String) throws -> WatchMetricSeriesEntity? {
        var descriptor = FetchDescriptor<WatchMetricSeriesEntity>(predicate: #Predicate<WatchMetricSeriesEntity> { $0.seriesKey == key })
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }

    private static func report(from entity: DriftReportEntity) throws -> CachedDriftReport {
        try PayloadCoding.decode(CachedDriftReport.self, from: entity.payload, kind: .driftReport, id: entity.workoutID.uuidString)
    }

    private static func series(from entity: WatchMetricSeriesEntity) throws -> WatchMetricSeries {
        try PayloadCoding.decode(WatchMetricSeries.self, from: entity.payload, kind: .watchMetricCache, id: entity.seriesKey)
    }
}
#endif
