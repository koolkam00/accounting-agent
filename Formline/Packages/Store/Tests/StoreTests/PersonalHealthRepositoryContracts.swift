import Core
import Foundation
import XCTest
@testable import Store

/// Behaviour every `HealthCacheRepository` must show. Expects an EMPTY repository.
enum HealthCacheRepositoryContract {
    static func cachesDriftReports(_ repository: any HealthCacheRepository, file: StaticString = #filePath, line: UInt = #line) async throws {
        let older = Sample.driftReport(1, start: Sample.date(0), algorithmVersion: 1)
        let newer = Sample.driftReport(2, start: Sample.date(86_400), algorithmVersion: 2)
        try await repository.saveDriftReport(older)
        try await repository.saveDriftReport(newer)

        let listed = try await repository.driftReports()
        XCTAssertEqual(listed, [newer, older], "most recent workout first", file: file, line: line)
        let cached = try await repository.driftReport(workoutID: older.workoutID)
        XCTAssertEqual(cached, older, file: file, line: line)

        var recomputed = older
        recomputed.algorithmVersion = 2
        recomputed.cachedAt = Sample.date(99_000)
        try await repository.saveDriftReport(recomputed)
        let replaced = try await repository.driftReport(workoutID: older.workoutID)
        XCTAssertEqual(replaced, recomputed, "one report per workout", file: file, line: line)

        // Rule: a cached report is only served to the drift analysis version that produced it.
        let current = try await repository.driftReport(workoutID: older.workoutID, algorithmVersion: 2)
        XCTAssertEqual(current, recomputed.report, file: file, line: line)
        let stale = try await repository.driftReport(workoutID: older.workoutID, algorithmVersion: 3)
        XCTAssertNil(stale, file: file, line: line)

        try await repository.saveDriftReport(Sample.driftReport(3, start: Sample.date(200_000), algorithmVersion: 1))
        let purged = try await repository.deleteDriftReports(notMatchingAlgorithmVersion: 2)
        XCTAssertEqual(purged, 1, file: file, line: line)
        let remaining = try await repository.driftReports().map(\.workoutID)
        XCTAssertEqual(remaining, [newer.workoutID, older.workoutID], file: file, line: line)

        let removed = try await repository.deleteDriftReport(workoutID: newer.workoutID)
        XCTAssertTrue(removed, file: file, line: line)
        let removedAgain = try await repository.deleteDriftReport(workoutID: newer.workoutID)
        XCTAssertFalse(removedAgain, file: file, line: line)
        let counts = try await repository.recordCounts()
        XCTAssertEqual(counts, [.driftReport: 1, .workoutShoeTag: 0, .watchMetricCache: 0], file: file, line: line)
    }

    static func tagsWorkoutsWithShoes(_ repository: any HealthCacheRepository, file: StaticString = #filePath, line: UInt = #line) async throws {
        let trainer = Sample.uuid(2001)
        let racer = Sample.uuid(2002)
        let workouts = [Sample.workout(1), Sample.workout(2), Sample.workout(3)]
        try await repository.setShoe(trainer, forWorkout: workouts[0].id)
        try await repository.setShoe(trainer, forWorkout: workouts[1].id)
        try await repository.setShoe(racer, forWorkout: workouts[2].id)

        let tags = try await repository.workoutShoeTags()
        XCTAssertEqual(tags, [
            WorkoutShoeTag(workoutID: workouts[0].id, shoeID: trainer), WorkoutShoeTag(workoutID: workouts[1].id, shoeID: trainer),
            WorkoutShoeTag(workoutID: workouts[2].id, shoeID: racer),
        ], file: file, line: line)

        try await repository.setShoe(racer, forWorkout: workouts[1].id)
        let retagged = try await repository.shoeID(forWorkout: workouts[1].id)
        XCTAssertEqual(retagged, racer, "one tag per workout", file: file, line: line)
        let tagged = try await repository.applyingShoeTag(to: workouts[1])
        XCTAssertEqual(tagged.shoeID, racer, file: file, line: line)

        try await repository.setShoe(nil, forWorkout: workouts[2].id)
        let untagged = try await repository.shoeID(forWorkout: workouts[2].id)
        XCTAssertNil(untagged, "nil removes the tag", file: file, line: line)
        try await repository.setShoe(nil, forWorkout: Sample.uuid(4999))

        let removed = try await repository.removeShoeTags(forShoe: racer)
        XCTAssertEqual(removed, 1, file: file, line: line)
        let left = try await repository.workoutShoeTags()
        XCTAssertEqual(left, [WorkoutShoeTag(workoutID: workouts[0].id, shoeID: trainer)], file: file, line: line)
        let counts = try await repository.recordCounts()
        XCTAssertEqual(counts, [.driftReport: 0, .workoutShoeTag: 1, .watchMetricCache: 0], file: file, line: line)
    }

    static func cachesWatchSeriesAndDeletesAll(_ repository: any HealthCacheRepository, file: StaticString = #filePath, line: UInt = #line) async throws {
        let cadence = Sample.watchSeries(1, metric: .watchCadence)
        let contact = Sample.watchSeries(1, metric: .watchGroundContactTime)
        let other = Sample.watchSeries(2, metric: .watchCadence)
        for series in [cadence, contact, other] {
            try await repository.saveWatchMetricSeries(series)
        }

        let cached = try await repository.watchMetricSeries(workoutID: cadence.workoutID, metric: .watchCadence)
        XCTAssertEqual(cached, cadence, file: file, line: line)
        let missing = try await repository.watchMetricSeries(workoutID: cadence.workoutID, metric: .watchPower)
        XCTAssertNil(missing, file: file, line: line)

        var longer = cadence
        longer.samples.append(TimedSample(t: 180, value: 168))
        try await repository.saveWatchMetricSeries(longer)
        let replaced = try await repository.watchMetricSeries(workoutID: cadence.workoutID, metric: .watchCadence)
        XCTAssertEqual(replaced, longer, "one series per workout and metric", file: file, line: line)
        let all = try await repository.allWatchMetricSeries()
        XCTAssertEqual(all, [longer, contact, other], file: file, line: line)

        let removed = try await repository.deleteWatchMetricSeries(workoutID: cadence.workoutID)
        XCTAssertEqual(removed, 2, file: file, line: line)

        try await repository.saveDriftReport(Sample.driftReport(1))
        try await repository.setShoe(Sample.uuid(2001), forWorkout: Sample.uuid(4001))
        let counts = try await repository.recordCounts()
        XCTAssertEqual(counts, [.driftReport: 1, .workoutShoeTag: 1, .watchMetricCache: 1], file: file, line: line)

        try await repository.deleteAll()
        let emptied = try await repository.recordCounts()
        XCTAssertEqual(emptied, [.driftReport: 0, .workoutShoeTag: 0, .watchMetricCache: 0], file: file, line: line)
        let reports = try await repository.driftReports()
        XCTAssertTrue(reports.isEmpty, file: file, line: line)
    }
}

/// Behaviour every `PainJournalRepository` must show (without the flag gate). Expects an EMPTY repository.
enum PainJournalRepositoryContract {
    static func storesEntriesAndPatterns(_ repository: any PainJournalRepository, file: StaticString = #filePath, line: UInt = #line) async throws {
        let older = Sample.painEntry(1, date: Sample.date(0))
        let newer = Sample.painEntry(2, date: Sample.date(86_400), region: "right calf")
        try await repository.save(older)
        try await repository.save(newer)

        let listed = try await repository.entries()
        XCTAssertEqual(listed, [newer, older], "newest first", file: file, line: line)
        var edited = older
        edited.intensity = 7
        edited.note = nil
        try await repository.save(edited)
        let stored = try await repository.entry(id: older.id)
        XCTAssertEqual(stored, edited, "save replaces the entry with the same id", file: file, line: line)

        let firstPatterns = [Sample.painPattern(1, computedAt: Sample.date(10)), Sample.painPattern(2, computedAt: Sample.date(20))]
        try await repository.replacePatterns(firstPatterns)
        let savedPatterns = try await repository.patterns()
        XCTAssertEqual(savedPatterns, [firstPatterns[1], firstPatterns[0]], "newest first", file: file, line: line)
        let recomputed = Sample.painPattern(1, computedAt: Sample.date(500))
        try await repository.replacePatterns([recomputed, recomputed])
        let replacedPatterns = try await repository.patterns()
        XCTAssertEqual(replacedPatterns, [recomputed], "replace drops the old set and duplicate ids", file: file, line: line)
        let counts = try await repository.recordCounts()
        XCTAssertEqual(counts, [.painEntry: 2, .painPattern: 1], file: file, line: line)

        let removed = try await repository.delete(id: newer.id)
        XCTAssertTrue(removed, file: file, line: line)
        let removedAgain = try await repository.delete(id: newer.id)
        XCTAssertFalse(removedAgain, file: file, line: line)
        let missing = try await repository.entry(id: newer.id)
        XCTAssertNil(missing, file: file, line: line)

        try await repository.deleteAll()
        let emptied = try await repository.recordCounts()
        XCTAssertEqual(emptied, [.painEntry: 0, .painPattern: 0], file: file, line: line)
        let entries = try await repository.entries()
        XCTAssertTrue(entries.isEmpty, file: file, line: line)
        let patterns = try await repository.patterns()
        XCTAssertTrue(patterns.isEmpty, file: file, line: line)
    }
}
