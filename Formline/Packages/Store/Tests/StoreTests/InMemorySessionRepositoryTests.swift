import Core
import XCTest
@testable import Store

final class InMemorySessionRepositoryTests: XCTestCase {
    func testSavesReadsAndReplaces() async throws {
        try await SessionRepositoryContract.savesReadsAndReplaces(InMemorySessionRepository())
    }

    func testUpdateThrowsRecordNotFoundForAMissingSession() async throws {
        try await SessionRepositoryContract.updateRequiresAStoredSession(InMemorySessionRepository())
    }

    func testListsNewestCaptureFirst() async throws {
        try await SessionRepositoryContract.listsNewestFirst(InMemorySessionRepository())
    }

    func testFiltersByViewEnvironmentShoeAndArchiveState() async throws {
        try await SessionRepositoryContract.filters(InMemorySessionRepository())
    }

    func testDeletesAndCounts() async throws {
        try await SessionRepositoryContract.deletesAndCounts(InMemorySessionRepository())
    }

    func testCanBeSeededAndKeepsTheLastOfDuplicateIDs() async throws {
        var later = Sample.session(1)
        later.note = "later"
        let repository = InMemorySessionRepository(sessions: [Sample.session(1), later, Sample.session(2)])
        let all = try await repository.allSessions()
        XCTAssertEqual(all.count, 2)
        let stored = await repository.session(id: later.id)
        XCTAssertEqual(stored?.note, "later")
    }

    func testStoredSessionExposesItsMediaFiles() {
        var session = Sample.session(1)
        XCTAssertEqual(session.mediaFiles, [])
        session.videoFileName = "a.mov"
        session.poseTrackFileName = "a.json"
        session.thumbnailFileName = "a.jpg"
        XCTAssertEqual(session.mediaFiles, [
            MediaFile(kind: .video, name: "a.mov"), MediaFile(kind: .poseTrack, name: "a.json"), MediaFile(kind: .thumbnail, name: "a.jpg"),
        ])
        XCTAssertEqual(session.id, session.analysis.id)
        XCTAssertEqual(session.capturedAt, session.analysis.capture.capturedAt)
    }

    func testSessionQueryAppliesANegativeLimitAsZero() {
        let sessions = [Sample.session(1), Sample.session(2)]
        XCTAssertEqual(SessionQuery(limit: -3).apply(to: sessions), [])
        XCTAssertEqual(SessionQuery(limit: 0).apply(to: sessions), [])
        XCTAssertEqual(SessionQuery(limit: 5).apply(to: sessions).count, 2)
    }
}
