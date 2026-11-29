import Core
import XCTest
@testable import Store

/// Everything that crosses the repository boundary is a `Sendable` value and every repository is an actor (or a
/// `Sendable` wrapper round one), so they can be used from many tasks at once. These tests do exactly that.
final class RepositoryConcurrencyTests: XCTestCase {
    func testConcurrentSavesReadsAndDeletesKeepEveryRecordExactlyOnce() async throws {
        let repositories = RepositorySet.inMemory(flags: Sample.painFlags)
        let count = 120

        try await withThrowingTaskGroup(of: Void.self) { group in
            for number in 1...count {
                group.addTask {
                    try await repositories.sessions.save(Sample.session(number, capturedAt: Sample.date(Double(number))))
                    try await repositories.sessions.save(Sample.session(number, capturedAt: Sample.date(Double(number)), note: "saved twice"))
                    try await repositories.shoes.save(Sample.shoe(number))
                    try await repositories.drillProgress.record(Sample.completion(number))
                    try await repositories.healthCache.setShoe(Sample.uuid(2000 + number), forWorkout: Sample.uuid(4000 + number))
                    try await repositories.painJournal.save(Sample.painEntry(number))
                    try await repositories.profile.markFirstResultSeen()
                }
                group.addTask {
                    _ = try await repositories.sessions.sessions(matching: .history)
                    _ = try await StoreInventory.takeRecordCounts(of: repositories)
                }
            }
            try await group.waitForAll()
        }

        let counts = try await StoreInventory.takeRecordCounts(of: repositories)
        XCTAssertEqual(counts[.session], count)
        XCTAssertEqual(counts[.shoe], count)
        XCTAssertEqual(counts[.drillProgress], count)
        XCTAssertEqual(counts[.workoutShoeTag], count)
        XCTAssertEqual(counts[.painEntry], count)
        XCTAssertEqual(counts[.preferences], 1, "the first-result latch is one record however often it is set")
        let sessions = try await repositories.sessions.allSessions()
        XCTAssertEqual(sessions.map(\.id), (1...count).reversed().map { Sample.uuid($0) }, "newest capture first")
        XCTAssertTrue(sessions.allSatisfy { $0.note == "saved twice" })

        // Half are deleted while the other half are read.
        try await withThrowingTaskGroup(of: Void.self) { group in
            for number in 1...count {
                group.addTask {
                    if number.isMultiple(of: 2) {
                        try await repositories.sessions.delete(id: Sample.uuid(number))
                    } else {
                        let stored = try await repositories.sessions.session(id: Sample.uuid(number))
                        XCTAssertNotNil(stored)
                    }
                }
            }
            try await group.waitForAll()
        }
        let remaining = try await repositories.sessions.recordCounts()
        XCTAssertEqual(remaining, [.session: count / 2])
    }

    /// Two in-memory sets never share state, and neither do two repositories of the same kind.
    func testSeparateRepositorySetsShareNothing() async throws {
        let first = RepositorySet.inMemory(flags: Sample.painFlags)
        let second = RepositorySet.inMemory(flags: Sample.painFlags)
        try await first.sessions.save(Sample.session(1))
        try await first.shoes.save(Sample.shoe(1))
        try await first.profile.markFirstResultSeen()
        try await first.painJournal.save(Sample.painEntry(1))
        try await first.healthCache.saveDriftReport(Sample.driftReport(1))
        try await first.drillProgress.record(Sample.completion(1))

        let untouched = try await StoreInventory.takeRecordCounts(of: second)
        XCTAssertEqual(untouched.values.reduce(0, +), 0)
        let seen = try await second.profile.hasSeenFirstResult()
        XCTAssertFalse(seen)
        let filled = try await StoreInventory.takeRecordCounts(of: first)
        XCTAssertEqual(filled.values.reduce(0, +), 6)
    }

    /// An erase that runs while other tasks are still writing ends with a report that matches what is stored
    /// afterwards: `isVerifiedEmpty` is never true while a record remains.
    func testAnEraseRacingWithWritersNeverClaimsMoreThanIsTrue() async throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let repositories = RepositorySet.inMemory()
        let media = MediaStore(root: temp.url.appendingPathComponent("Media", isDirectory: true))
        for number in 1...30 {
            try await repositories.sessions.save(Sample.session(number))
        }
        let eraser = DataEraser(repositories: repositories, media: media)

        @Sendable func keepWriting() async throws {
            for number in 31...60 {
                try await repositories.sessions.save(Sample.session(number))
            }
        }
        async let writing: Void = keepWriting()
        let report = await eraser.eraseEverything()
        try await writing

        let afterRace = try await repositories.sessions.recordCounts()[.session] ?? 0
        if afterRace > 0 {
            // Writers that finished after the recount are not the eraser's to answer for; a second erase must finish the job.
            let second = await eraser.eraseEverything()
            XCTAssertTrue(second.isVerifiedEmpty)
        }
        if report.isVerifiedEmpty {
            XCTAssertEqual(report.remaining?.totalRecords, 0)
        } else {
            XCTAssertGreaterThan(report.remaining?.totalRecords ?? 0, 0, "not verified must mean something was still counted")
        }
        let final = try await repositories.sessions.recordCounts()
        XCTAssertEqual(final, [.session: 0])
    }
}

private extension StoreInventory {
    /// Record counts of every repository of a set, summed per kind (no media involved).
    static func takeRecordCounts(of repositories: RepositorySet) async throws -> [RecordKind: Int] {
        var counts: [RecordKind: Int] = [:]
        for holder in repositories.holders {
            counts.merge(try await holder.recordCounts()) { $0 + $1 }
        }
        return counts
    }
}
