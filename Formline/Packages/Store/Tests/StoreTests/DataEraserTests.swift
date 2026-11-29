import Core
import XCTest
@testable import Store

final class DataEraserTests: XCTestCase {
    /// Puts at least one record of every `RecordKind` into the store.
    private func fill(_ repositories: RepositorySet, _ media: MediaStore, _ temp: TemporaryDirectory) async throws {
        var session = Sample.session(1)
        session.videoFileName = try await media.importFile(at: try temp.makeFile(named: "a.mov", contents: "0123456789"), as: .video, sessionID: session.id)
        session.poseTrackFileName = try await media.savePoseTrack(Sample.poseTrack(), sessionID: session.id)
        session.thumbnailFileName = try await media.write(Data([1, 2, 3]), as: .thumbnail, sessionID: session.id)
        try await repositories.sessions.save(session)
        try await repositories.sessions.save(Sample.session(2, isArchived: true))
        try await repositories.shoes.save(Sample.shoe(1))
        try await repositories.profile.saveRunnerProfile(RunnerProfile(heightCm: 170))
        try await repositories.profile.saveDisplayPreferences(DisplayPreferences(units: .imperial))
        try await repositories.profile.saveOnboardingState(OnboardingState(isComplete: true))
        try await repositories.profile.markFirstResultSeen()
        try await repositories.drillProgress.record(Sample.completion(1))
        try await repositories.healthCache.saveDriftReport(Sample.driftReport(1))
        try await repositories.healthCache.setShoe(Sample.uuid(2001), forWorkout: Sample.uuid(4001))
        try await repositories.healthCache.saveWatchMetricSeries(Sample.watchSeries(1))
        try await repositories.painJournal.save(Sample.painEntry(1))
        try await repositories.painJournal.replacePatterns([Sample.painPattern(1)])
    }

    func testInventoryCountsEveryRecordKindAndTheMediaFiles() async throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let repositories = RepositorySet.inMemory(flags: Sample.painFlags)
        let media = MediaStore(root: temp.url.appendingPathComponent("Media", isDirectory: true))
        let empty = try await StoreInventory.take(repositories: repositories, media: media)
        XCTAssertTrue(empty.isEmpty)
        XCTAssertEqual(Set(empty.recordCounts.keys), Set(RecordKind.allCases))

        try await fill(repositories, media, temp)
        let inventory = try await StoreInventory.take(repositories: repositories, media: media)

        XCTAssertEqual(inventory.nonEmptyKinds, RecordKind.allCases, "the fixture stores every kind of record")
        XCTAssertEqual(inventory.count(of: .session), 2)
        XCTAssertEqual(inventory.count(of: .preferences), 3)
        XCTAssertEqual(inventory.totalRecords, 15)
        XCTAssertEqual(inventory.mediaFileCount, 3)
        XCTAssertGreaterThan(inventory.mediaBytes, 13)
        XCTAssertFalse(inventory.isEmpty)
    }

    /// Rule: after "Delete everything" the counts must all be zero: no record of any kind and no media file.
    func testEraseEverythingLeavesZeroRecordsAndZeroFiles() async throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let repositories = RepositorySet.inMemory(flags: Sample.painFlags)
        let media = MediaStore(root: temp.url.appendingPathComponent("Media", isDirectory: true))
        try await fill(repositories, media, temp)

        let report = await DataEraser(repositories: repositories, media: media).eraseEverything()

        XCTAssertTrue(report.isVerifiedEmpty)
        XCTAssertEqual(report.failures, [])
        XCTAssertEqual(report.before?.totalRecords, 15)
        XCTAssertEqual(report.before?.mediaFileCount, 3)
        let remaining = try XCTUnwrap(report.remaining)
        for kind in RecordKind.allCases {
            XCTAssertEqual(remaining.count(of: kind), 0, "\(kind) records remain")
        }
        XCTAssertEqual(remaining.mediaFileCount, 0)
        XCTAssertEqual(remaining.mediaBytes, 0)

        // Checked again directly, not through the report.
        XCTAssertFalse(FileManager.default.fileExists(atPath: media.root.path), "the media folder is gone")
        let sessions = try await repositories.sessions.allSessions()
        XCTAssertTrue(sessions.isEmpty)
        let shoes = try await repositories.shoes.allShoes()
        XCTAssertTrue(shoes.isEmpty)
        let completions = try await repositories.drillProgress.allCompletions()
        XCTAssertTrue(completions.isEmpty)
        let reports = try await repositories.healthCache.driftReports()
        XCTAssertTrue(reports.isEmpty)
        let tags = try await repositories.healthCache.workoutShoeTags()
        XCTAssertTrue(tags.isEmpty)
        let series = try await repositories.healthCache.allWatchMetricSeries()
        XCTAssertTrue(series.isEmpty)
        let entries = try await repositories.painJournal.entries()
        XCTAssertTrue(entries.isEmpty)
        let patterns = try await repositories.painJournal.patterns()
        XCTAssertTrue(patterns.isEmpty)
        let profile = try await repositories.profile.runnerProfile()
        XCTAssertEqual(profile, RunnerProfile())
        let seenFirstResult = try await repositories.profile.hasSeenFirstResult()
        XCTAssertFalse(seenFirstResult, "the paywall latch is reset with everything else")
    }

    /// The pain journal is erased even when its flag has been turned off since the data was written.
    func testEraseReachesThePainJournalWhileItsFlagIsOff() async throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let journal = InMemoryPainJournalRepository()
        await journal.save(Sample.painEntry(1))
        let repositories = RepositorySet(sessions: InMemorySessionRepository(), shoes: InMemoryShoeRepository(),
                                         profile: InMemoryProfileRepository(), drillProgress: InMemoryDrillProgressRepository(),
                                         healthCache: InMemoryHealthCacheRepository(), painJournal: journal, flags: .defaults)
        let media = MediaStore(root: temp.url.appendingPathComponent("Media", isDirectory: true))

        let report = await DataEraser(repositories: repositories, media: media).eraseEverything()

        XCTAssertEqual(report.before?.count(of: .painEntry), 1)
        XCTAssertTrue(report.isVerifiedEmpty)
        let entries = await journal.entries()
        XCTAssertTrue(entries.isEmpty)
    }

    func testErasingAnEmptyStoreIsVerifiedEmpty() async throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let media = MediaStore(root: temp.url.appendingPathComponent("Media", isDirectory: true))
        let report = await DataEraser(repositories: .inMemory(), media: media).eraseEverything()
        XCTAssertTrue(report.isVerifiedEmpty)
        XCTAssertEqual(report.before?.isEmpty, true)
    }

    /// A repository that cannot be emptied is named in the report, the others are still emptied, and the report
    /// is not "verified empty".
    func testAFailingRepositoryIsReportedAndTheOthersAreStillErased() async throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let shoes = UndeletableShoeRepository()
        let repositories = RepositorySet(sessions: InMemorySessionRepository(sessions: [Sample.session(1)]), shoes: shoes,
                                         profile: InMemoryProfileRepository(hasSeenFirstResult: true),
                                         drillProgress: InMemoryDrillProgressRepository(), healthCache: InMemoryHealthCacheRepository(),
                                         painJournal: InMemoryPainJournalRepository(), flags: .defaults)
        let media = MediaStore(root: temp.url.appendingPathComponent("Media", isDirectory: true))
        try await media.write(Data([1]), as: .thumbnail, sessionID: Sample.uuid(1))

        let report = await DataEraser(repositories: repositories, media: media).eraseEverything()

        XCTAssertFalse(report.isVerifiedEmpty)
        XCTAssertEqual(report.failures.map(\.area), [.shoes])
        XCTAssertEqual(report.remaining?.nonEmptyKinds, [.shoe])
        XCTAssertEqual(report.remaining?.count(of: .session), 0)
        XCTAssertEqual(report.remaining?.count(of: .preferences), 0)
        XCTAssertEqual(report.remaining?.mediaFileCount, 0)
    }

    func testAReportWithoutARecountIsNotVerified() {
        let empty = StoreInventory(recordCounts: [:], mediaFileCount: 0, mediaBytes: 0)
        XCTAssertTrue(ErasureReport(before: nil, remaining: empty, failures: []).isVerifiedEmpty)
        XCTAssertFalse(ErasureReport(before: nil, remaining: nil, failures: []).isVerifiedEmpty)
        XCTAssertFalse(ErasureReport(before: nil, remaining: empty, failures: [ErasureFailure(area: .media, reason: "x")]).isVerifiedEmpty)
        let leftover = StoreInventory(recordCounts: [:], mediaFileCount: 1, mediaBytes: 0)
        XCTAssertFalse(ErasureReport(before: nil, remaining: leftover, failures: []).isVerifiedEmpty)
    }
}

/// Test double: a shoe repository whose `deleteAll` always fails.
private actor UndeletableShoeRepository: ShoeRepository {
    struct Refused: Error {}

    func save(_ shoe: Shoe) {}
    func shoe(id: UUID) -> Shoe? { nil }
    func shoes(includingRetired: Bool) -> [Shoe] { [Sample.shoe(1)] }
    func delete(id: UUID) -> Bool { false }
    func recordCounts() -> [RecordKind: Int] { [.shoe: 1] }
    func deleteAll() throws { throw Refused() }
}
