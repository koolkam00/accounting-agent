#if canImport(SwiftData)
import Core
import SwiftData
import XCTest
@testable import Store

/// The SwiftData repositories against in-memory `ModelContainer`s. They must pass exactly the same contract
/// checks as the in-memory repositories.
final class SwiftDataRepositoryTests: XCTestCase {
    /// A fresh, empty set of stores per call; the label keeps the in-memory configurations of different tests apart.
    private func makeRepositories(_ label: String) async throws -> RepositorySet {
        try await FormlineModelContainers.inMemory(label: label).makeRepositories(flags: Sample.painFlags)
    }

    func testSessionRepositoryRoundTrips() async throws {
        try await SessionRepositoryContract.savesReadsAndReplaces(try await makeRepositories("sessions-save").sessions)
        try await SessionRepositoryContract.updateRequiresAStoredSession(try await makeRepositories("sessions-update").sessions)
        try await SessionRepositoryContract.listsNewestFirst(try await makeRepositories("sessions-order").sessions)
        try await SessionRepositoryContract.filters(try await makeRepositories("sessions-filter").sessions)
        try await SessionRepositoryContract.deletesAndCounts(try await makeRepositories("sessions-delete").sessions)
    }

    func testShoeRepositoryRoundTrips() async throws {
        try await ShoeRepositoryContract.storesListsAndDeletes(try await makeRepositories("shoes").shoes)
    }

    func testProfileRepositoryRoundTrips() async throws {
        try await ProfileRepositoryContract.startsWithDefaults(try await makeRepositories("profile-defaults").profile)
        try await ProfileRepositoryContract.storesProfilePreferencesAndOnboarding(try await makeRepositories("profile-store").profile)
        try await ProfileRepositoryContract.firstResultLatchIsOneWay(try await makeRepositories("profile-latch").profile)
    }

    func testDrillProgressRepositoryRoundTrips() async throws {
        try await DrillProgressRepositoryContract.recordsListsAndDeletes(try await makeRepositories("drills").drillProgress)
    }

    func testHealthCacheRepositoryRoundTrips() async throws {
        try await HealthCacheRepositoryContract.cachesDriftReports(try await makeRepositories("health-drift").healthCache)
        try await HealthCacheRepositoryContract.tagsWorkoutsWithShoes(try await makeRepositories("health-tags").healthCache)
        try await HealthCacheRepositoryContract.cachesWatchSeriesAndDeletesAll(try await makeRepositories("health-series").healthCache)
    }

    func testPainJournalRepositoryRoundTrips() async throws {
        try await PainJournalRepositoryContract.storesEntriesAndPatterns(try await makeRepositories("pain").painJournal)
    }

    func testPainJournalIsGatedByItsFlag() async throws {
        let repositories = try await FormlineModelContainers.inMemory(label: "pain-gate").makeRepositories()
        do {
            try await repositories.painJournal.save(Sample.painEntry(1))
            XCTFail("flag painJournal is off by default, so the write must be refused")
        } catch {
            XCTAssertEqual(error as? StoreError, .featureDisabled(.painJournal))
        }
    }

    func testEachRepositoryCountsExactlyItsOwnRecordKinds() async throws {
        let repositories = try await makeRepositories("counts")
        var seen: [RecordKind] = []
        for holder in repositories.holders {
            let counted = try await holder.recordCounts()
            XCTAssertEqual(Set(counted.keys), Set(type(of: holder).recordKinds), "\(type(of: holder))")
            seen += counted.keys
        }
        XCTAssertEqual(Set(seen), Set(RecordKind.allCases).subtracting(MediaStore.recordKinds))
        XCTAssertEqual(seen.count, RecordKind.allCases.count - MediaStore.recordKinds.count)
    }

    func testExportAndEraseWorkOnSwiftDataStores() async throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let repositories = try await makeRepositories("export-erase")
        let media = MediaStore(root: temp.url.appendingPathComponent("Media", isDirectory: true))
        var session = Sample.session(1, note: "exported")
        session.videoFileName = try await media.importFile(at: try temp.makeFile(named: "a.mov"), as: .video, sessionID: session.id)
        try await repositories.sessions.save(session)
        try await repositories.shoes.save(Sample.shoe(1))
        try await repositories.profile.markFirstResultSeen()
        try await repositories.drillProgress.record(Sample.completion(1))
        try await repositories.healthCache.saveDriftReport(Sample.driftReport(1))
        try await repositories.painJournal.save(Sample.painEntry(1))

        let exporter = DataExporter(repositories: repositories, media: media, clock: ManualDateProvider(Sample.date(5000)))
        let folder = try await exporter.export(into: temp.url.appendingPathComponent("Exports", isDirectory: true))
        let decoder = ExportCoding.makeDecoder()
        let sessions = try decoder.decode([StoredSession].self, from: Data(contentsOf: folder.appendingPathComponent(ExportFile.sessions.fileName)))
        XCTAssertEqual(sessions, [session])
        let health = try decoder.decode(ExportedHealthCache.self, from: Data(contentsOf: folder.appendingPathComponent(ExportFile.healthCache.fileName)))
        XCTAssertEqual(health.driftReports, [Sample.driftReport(1)])

        let report = await DataEraser(repositories: repositories, media: media).eraseEverything()
        XCTAssertTrue(report.isVerifiedEmpty)
        XCTAssertEqual(report.before?.totalRecords, 7)
        let remaining = try XCTUnwrap(report.remaining)
        for kind in RecordKind.allCases {
            XCTAssertEqual(remaining.count(of: kind), 0, "\(kind) records remain")
        }
        let seenFirstResult = try await repositories.profile.hasSeenFirstResult()
        XCTAssertFalse(seenFirstResult)
    }

    func testEachOnDiskStoreWritesItsOwnFileAndDataSurvivesReopening() async throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let directory = temp.url.appendingPathComponent("Stores", isDirectory: true)
        let session = Sample.session(1, note: "kept")
        do {
            let repositories = try await FormlineModelContainers.onDisk(in: directory).makeRepositories(flags: Sample.painFlags)
            try await repositories.sessions.save(session)
            try await repositories.healthCache.setShoe(Sample.uuid(2001), forWorkout: Sample.uuid(4001))
            try await repositories.painJournal.save(Sample.painEntry(1))
        }
        // One write went to each store, so each store's own file must now exist.
        let layout = StoreFileLayout(root: directory)
        for database in StoreDatabase.allCases {
            XCTAssertTrue(FileManager.default.fileExists(atPath: layout.storeURL(for: database).path), "\(database) has no store file")
        }

        let reopened = try await FormlineModelContainers.onDisk(in: directory).makeRepositories(flags: Sample.painFlags)
        let stored = try await reopened.sessions.session(id: session.id)
        XCTAssertEqual(stored, session)
        let shoe = try await reopened.healthCache.shoeID(forWorkout: Sample.uuid(4001))
        XCTAssertEqual(shoe, Sample.uuid(2001))
        let entries = try await reopened.painJournal.entries()
        XCTAssertEqual(entries, [Sample.painEntry(1)])
    }
}
#endif
