import Core
import Foundation
import XCTest
@testable import Store

/// Behaviour every `SessionRepository` must show. Run against the in-memory repository on every platform and
/// against the SwiftData repository where SwiftData exists, so the two cannot drift apart.
/// Each check expects an EMPTY repository.
enum SessionRepositoryContract {
    static func savesReadsAndReplaces(_ repository: any SessionRepository, file: StaticString = #filePath, line: UInt = #line) async throws {
        let session = Sample.session(1, note: "first")
        try await repository.save(session)
        let stored = try await repository.session(id: session.id)
        XCTAssertEqual(stored, session, file: file, line: line)

        var edited = session
        edited.note = "second"
        edited.videoFileName = "\(session.id.uuidString).mov"
        edited.poseTrackFileName = "\(session.id.uuidString).json"
        edited.thumbnailFileName = "\(session.id.uuidString).jpg"
        try await repository.save(edited)
        let replaced = try await repository.session(id: session.id)
        XCTAssertEqual(replaced, edited, "save replaces the session with the same id", file: file, line: line)
        let count = try await repository.recordCounts()[.session]
        XCTAssertEqual(count, 1, "saving twice must not duplicate", file: file, line: line)

        let missing = try await repository.session(id: Sample.uuid(99))
        XCTAssertNil(missing, file: file, line: line)
    }

    /// Rule: `update` throws `recordNotFound` for a session that is not stored, and stores nothing.
    static func updateRequiresAStoredSession(_ repository: any SessionRepository, file: StaticString = #filePath, line: UInt = #line) async throws {
        let session = Sample.session(1)
        do {
            try await repository.update(session)
            XCTFail("update of a missing session must throw", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? StoreError, .recordNotFound(.session, id: session.id.uuidString), file: file, line: line)
        }
        let afterFailedUpdate = try await repository.allSessions()
        XCTAssertTrue(afterFailedUpdate.isEmpty, "a failed update must not create the session", file: file, line: line)

        try await repository.save(session)
        var archived = session
        archived.isArchived = true
        archived.note = "hidden"
        try await repository.update(archived)
        let stored = try await repository.session(id: session.id)
        XCTAssertEqual(stored, archived, file: file, line: line)
    }

    /// Rule: lists are newest capture first; ties go to the newest analysis, then to the lower id.
    static func listsNewestFirst(_ repository: any SessionRepository, file: StaticString = #filePath, line: UInt = #line) async throws {
        let oldest = Sample.session(1, capturedAt: Sample.date(0))
        let newest = Sample.session(2, capturedAt: Sample.date(200))
        let middle = Sample.session(3, capturedAt: Sample.date(100))
        let middleReanalysed = Sample.session(4, capturedAt: Sample.date(100), createdAt: Sample.date(900))
        let middleTwin = Sample.session(5, capturedAt: Sample.date(100))
        for session in [oldest, newest, middle, middleReanalysed, middleTwin] {
            try await repository.save(session)
        }
        let listed = try await repository.sessions(matching: .history).map(\.id)
        XCTAssertEqual(listed, [newest.id, middleReanalysed.id, middle.id, middleTwin.id, oldest.id], file: file, line: line)

        let limited = try await repository.sessions(matching: SessionQuery(limit: 2)).map(\.id)
        XCTAssertEqual(limited, [newest.id, middleReanalysed.id], "the limit keeps the newest", file: file, line: line)
        let analyses = try await repository.analyses().map(\.id)
        XCTAssertEqual(analyses, listed, file: file, line: line)
    }

    /// Rule: filter by view and environment (and shoe); archived sessions are listed only when asked for.
    static func filters(_ repository: any SessionRepository, file: StaticString = #filePath, line: UInt = #line) async throws {
        let shoe = Sample.uuid(2001)
        let sideOutdoor = Sample.session(1, capturedAt: Sample.date(50), view: .side, environment: .outdoor)
        let sideTreadmill = Sample.session(2, capturedAt: Sample.date(40), view: .side, environment: .treadmill)
        let rearTreadmill = Sample.session(3, capturedAt: Sample.date(30), view: .rear, environment: .treadmill)
        let archived = Sample.session(4, capturedAt: Sample.date(20), view: .side, environment: .outdoor, isArchived: true)
        let inShoe = Sample.session(5, capturedAt: Sample.date(10), view: .side, environment: .outdoor, shoeID: shoe)
        for session in [sideOutdoor, sideTreadmill, rearTreadmill, archived, inShoe] {
            try await repository.save(session)
        }

        func ids(_ query: SessionQuery) async throws -> [UUID] {
            try await repository.sessions(matching: query).map(\.id)
        }
        let history = try await ids(.history)
        XCTAssertEqual(history, [sideOutdoor.id, sideTreadmill.id, rearTreadmill.id, inShoe.id], file: file, line: line)
        let everything = try await ids(.everything)
        XCTAssertEqual(everything, [sideOutdoor.id, sideTreadmill.id, rearTreadmill.id, archived.id, inShoe.id], file: file, line: line)
        let side = try await ids(SessionQuery(view: .side))
        XCTAssertEqual(side, [sideOutdoor.id, sideTreadmill.id, inShoe.id], file: file, line: line)
        let sideWithArchived = try await ids(SessionQuery(view: .side, includeArchived: true))
        XCTAssertEqual(sideWithArchived, [sideOutdoor.id, sideTreadmill.id, archived.id, inShoe.id], file: file, line: line)
        let treadmill = try await ids(SessionQuery(environment: .treadmill))
        XCTAssertEqual(treadmill, [sideTreadmill.id, rearTreadmill.id], file: file, line: line)
        let outdoorWithArchived = try await ids(SessionQuery(environment: .outdoor, includeArchived: true))
        XCTAssertEqual(outdoorWithArchived, [sideOutdoor.id, archived.id, inShoe.id], file: file, line: line)
        let rearOnTreadmill = try await ids(SessionQuery(view: .rear, environment: .treadmill))
        XCTAssertEqual(rearOnTreadmill, [rearTreadmill.id], file: file, line: line)
        let sideOutdoorWithArchived = try await ids(SessionQuery(view: .side, environment: .outdoor, includeArchived: true))
        XCTAssertEqual(sideOutdoorWithArchived, [sideOutdoor.id, archived.id, inShoe.id], file: file, line: line)
        let rearOutdoor = try await ids(SessionQuery(view: .rear, environment: .outdoor))
        XCTAssertEqual(rearOutdoor, [], file: file, line: line)
        let wornShoe = try await ids(SessionQuery(shoeID: shoe))
        XCTAssertEqual(wornShoe, [inShoe.id], file: file, line: line)
    }

    static func deletesAndCounts(_ repository: any SessionRepository, file: StaticString = #filePath, line: UInt = #line) async throws {
        let empty = try await repository.recordCounts()
        XCTAssertEqual(empty, [.session: 0], file: file, line: line)

        let first = Sample.session(1)
        let second = Sample.session(2, isArchived: true)
        try await repository.save(first)
        try await repository.save(second)
        let two = try await repository.recordCounts()
        XCTAssertEqual(two, [.session: 2], "archived sessions are counted", file: file, line: line)

        let removed = try await repository.delete(id: first.id)
        XCTAssertTrue(removed, file: file, line: line)
        let removedAgain = try await repository.delete(id: first.id)
        XCTAssertFalse(removedAgain, file: file, line: line)
        let gone = try await repository.session(id: first.id)
        XCTAssertNil(gone, file: file, line: line)

        try await repository.deleteAll()
        let afterDeleteAll = try await repository.recordCounts()
        XCTAssertEqual(afterDeleteAll, [.session: 0], file: file, line: line)
        let none = try await repository.allSessions()
        XCTAssertTrue(none.isEmpty, file: file, line: line)
    }
}
