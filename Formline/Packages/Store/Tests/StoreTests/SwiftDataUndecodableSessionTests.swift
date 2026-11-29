#if canImport(SwiftData)
import Core
import SwiftData
import XCTest
@testable import Store

/// The SwiftData side of `UndecodableSessionTests`: a row whose payload cannot be decoded is planted straight
/// into the main store, behind the repository's back, the way an older or newer app version could leave one.
final class SwiftDataUndecodableSessionTests: XCTestCase {
    /// Inserts a session row with an unreadable payload through a context of its own and saves it.
    private static func plantUnreadableRow(id: UUID, videoFileName: String, in container: ModelContainer) throws {
        let context = ModelContext(container)
        let row = SessionRow(sessionID: id, capturedAt: Sample.date(999), viewRaw: CameraView.side.rawValue,
                             environmentRaw: CaptureEnvironment.outdoor.rawValue, isArchived: false, videoFileName: videoFileName,
                             poseTrackFileName: nil, thumbnailFileName: nil, note: nil, analysisPayload: Data("{}".utf8))
        context.insert(SessionEntity(row))
        try context.save()
    }

    func testARowWithAnUnreadablePayloadIsLeftOutOfListsButKeepsItsMediaAndCanBeDeleted() async throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let containers = try FormlineModelContainers.inMemory(label: "undecodable-session")
        let media = MediaStore(root: temp.url.appendingPathComponent("Media", isDirectory: true))
        let brokenID = Sample.uuid(2)
        let brokenVideo = MediaFile(kind: .video, name: try await media.importFile(at: try temp.makeFile(named: "old.mov"), as: .video, sessionID: brokenID))
        try Self.plantUnreadableRow(id: brokenID, videoFileName: brokenVideo.name, in: containers.main)

        let repositories = await containers.makeRepositories()
        var readable = Sample.session(1)
        readable.videoFileName = try await media.importFile(at: try temp.makeFile(named: "new.mov"), as: .video, sessionID: readable.id)
        try await repositories.sessions.save(readable)
        let stray = MediaFile(kind: .video, name: try await media.importFile(at: try temp.makeFile(named: "stray.mov"), as: .video, sessionID: Sample.uuid(3)))

        let listed = try await repositories.sessions.allSessions()
        XCTAssertEqual(listed, [readable], "the unreadable row is skipped, not thrown")
        let counted = try await repositories.sessions.recordCounts()
        XCTAssertEqual(counted, [.session: 2], "but it is counted")
        do {
            _ = try await repositories.sessions.session(id: brokenID)
            XCTFail("reading the unreadable session by id must throw")
        } catch {
            XCTAssertEqual(error as? StoreError, .corruptPayload(.session, id: brokenID.uuidString))
        }
        let referenced = try await repositories.sessions.referencedMediaFiles()
        XCTAssertEqual(referenced, Set(readable.mediaFiles + [brokenVideo]), "references are read without decoding")

        let library = SessionLibrary(sessions: repositories.sessions, media: media)
        let removed = try await library.removeOrphanedMedia()
        XCTAssertEqual(removed, [stray])
        XCTAssertTrue(media.exists(brokenVideo), "the unreadable session keeps its video")

        let deleted = try await library.delete(sessionID: brokenID)
        XCTAssertTrue(deleted)
        XCTAssertFalse(media.exists(brokenVideo))
        let countedAfter = try await repositories.sessions.recordCounts()
        XCTAssertEqual(countedAfter, [.session: 1])
    }

    /// Saving a readable session over an unreadable row with the same id repairs it.
    func testSavingOverAnUnreadableRowReplacesIt() async throws {
        let containers = try FormlineModelContainers.inMemory(label: "undecodable-repair")
        let session = Sample.session(2, note: "re-analysed")
        try Self.plantUnreadableRow(id: session.id, videoFileName: "x.mov", in: containers.main)
        let repositories = await containers.makeRepositories()

        try await repositories.sessions.save(session)

        let stored = try await repositories.sessions.session(id: session.id)
        XCTAssertEqual(stored, session)
        let counted = try await repositories.sessions.recordCounts()
        XCTAssertEqual(counted, [.session: 1], "the row is replaced, not duplicated")
    }

    /// Replacing patterns is one unit: ids that stay are updated in place, the rest go, and an empty list
    /// leaves none.
    func testReplacingPatternsUpdatesKeepsAndRemovesInOneStep() async throws {
        let journal = try await FormlineModelContainers.inMemory(label: "pattern-replace").makeRepositories(flags: Sample.painFlags).painJournal
        try await journal.replacePatterns([Sample.painPattern(1, computedAt: Sample.date(1)), Sample.painPattern(2, computedAt: Sample.date(2)),
                                           Sample.painPattern(3, computedAt: Sample.date(3))])

        let kept = Sample.painPattern(2, computedAt: Sample.date(50))
        let added = Sample.painPattern(4, computedAt: Sample.date(40))
        try await journal.replacePatterns([added, kept])

        let stored = try await journal.patterns()
        XCTAssertEqual(stored, [kept, added], "newest first; 1 and 3 are gone, 2 carries its new date")
        let counted = try await journal.recordCounts()
        XCTAssertEqual(counted[.painPattern], 2)

        try await journal.replacePatterns([])
        let none = try await journal.patterns()
        XCTAssertEqual(none, [])
    }
}
#endif
