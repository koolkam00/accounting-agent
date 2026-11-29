import Core
import XCTest
@testable import Store

final class InMemoryHealthCacheRepositoryTests: XCTestCase {
    func testCachesDriftReportsPerWorkoutAndAlgorithmVersion() async throws {
        try await HealthCacheRepositoryContract.cachesDriftReports(InMemoryHealthCacheRepository())
    }

    func testTagsWorkoutsWithShoes() async throws {
        try await HealthCacheRepositoryContract.tagsWorkoutsWithShoes(InMemoryHealthCacheRepository())
    }

    func testCachesWatchSeriesAndDeletesAll() async throws {
        try await HealthCacheRepositoryContract.cachesWatchSeriesAndDeletesAll(InMemoryHealthCacheRepository())
    }
}

final class InMemoryPainJournalRepositoryTests: XCTestCase {
    func testStoresEntriesAndPatterns() async throws {
        try await PainJournalRepositoryContract.storesEntriesAndPatterns(InMemoryPainJournalRepository())
    }
}

/// Rule: "[v1.1] items … always behind their FeatureFlag (off by default)". The pain journal accepts writes only
/// while flag `painJournal` is on; patterns also need `painPatterns`. Reading and deleting always work.
final class FlagGatedPainJournalRepositoryTests: XCTestCase {
    func testWritesAreRefusedWhilePainJournalFlagIsOff() async throws {
        let base = InMemoryPainJournalRepository()
        let gated = FlagGatedPainJournalRepository(base, flags: .defaults)
        do {
            try await gated.save(Sample.painEntry(1))
            XCTFail("the flag is off by default, so the write must be refused")
        } catch {
            XCTAssertEqual(error as? StoreError, .featureDisabled(.painJournal))
        }
        do {
            try await gated.replacePatterns([Sample.painPattern(1)])
            XCTFail("patterns must be refused too")
        } catch {
            XCTAssertEqual(error as? StoreError, .featureDisabled(.painJournal))
        }
        let counts = await base.recordCounts()
        XCTAssertEqual(counts, [.painEntry: 0, .painPattern: 0], "nothing reached the journal")
    }

    func testPatternsAlsoNeedThePainPatternsFlag() async throws {
        let gated = FlagGatedPainJournalRepository(InMemoryPainJournalRepository(), flags: FeatureFlags(overrides: [.painJournal: true]))
        try await gated.save(Sample.painEntry(1))
        do {
            try await gated.replacePatterns([Sample.painPattern(1)])
            XCTFail("painPatterns is off, so patterns must be refused")
        } catch {
            XCTAssertEqual(error as? StoreError, .featureDisabled(.painPatterns))
        }
        let counts = try await gated.recordCounts()
        XCTAssertEqual(counts, [.painEntry: 1, .painPattern: 0])
    }

    func testBehavesLikeThePlainRepositoryWhenBothFlagsAreOn() async throws {
        let gated = FlagGatedPainJournalRepository(InMemoryPainJournalRepository(), flags: Sample.painFlags)
        try await PainJournalRepositoryContract.storesEntriesAndPatterns(gated)
    }

    func testDataWrittenWhileTheFlagWasOnCanStillBeReadAndErasedAfterItIsTurnedOff() async throws {
        let base = InMemoryPainJournalRepository()
        try await FlagGatedPainJournalRepository(base, flags: Sample.painFlags).save(Sample.painEntry(1))
        try await FlagGatedPainJournalRepository(base, flags: Sample.painFlags).replacePatterns([Sample.painPattern(1)])

        let gatedOff = FlagGatedPainJournalRepository(base, flags: .defaults)
        let entries = try await gatedOff.entries()
        XCTAssertEqual(entries, [Sample.painEntry(1)])
        let entry = try await gatedOff.entry(id: Sample.painEntry(1).id)
        XCTAssertEqual(entry, Sample.painEntry(1))
        let patterns = try await gatedOff.patterns()
        XCTAssertEqual(patterns, [Sample.painPattern(1)])
        let removed = try await gatedOff.delete(id: Sample.painEntry(1).id)
        XCTAssertTrue(removed)
        try await gatedOff.deleteAll()
        let counts = try await gatedOff.recordCounts()
        XCTAssertEqual(counts, [.painEntry: 0, .painPattern: 0])
    }

    func testRepositorySetGatesThePainJournalWithItsFlags() async throws {
        let defaults = RepositorySet.inMemory()
        do {
            try await defaults.painJournal.save(Sample.painEntry(1))
            XCTFail("RepositorySet must gate the pain journal")
        } catch {
            XCTAssertEqual(error as? StoreError, .featureDisabled(.painJournal))
        }
        let enabled = RepositorySet.inMemory(flags: Sample.painFlags)
        try await enabled.painJournal.save(Sample.painEntry(1))
        let entries = try await enabled.painJournal.entries()
        XCTAssertEqual(entries.count, 1)
    }
}
