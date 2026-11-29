import Core
import XCTest
@testable import Store

final class SessionLibraryTests: XCTestCase {
    private func storeSession(_ number: Int, in repository: InMemorySessionRepository, media: MediaStore, temp: TemporaryDirectory) async throws -> StoredSession {
        var session = Sample.session(number)
        session.videoFileName = try await media.importFile(at: try temp.makeFile(named: "clip\(number).mov"), as: .video, sessionID: session.id)
        session.poseTrackFileName = try await media.savePoseTrack(Sample.poseTrack(), sessionID: session.id)
        session.thumbnailFileName = try await media.write(Data([1]), as: .thumbnail, sessionID: session.id)
        await repository.save(session)
        return session
    }

    func testDeletingASessionDeletesItsMediaAndNothingElse() async throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let repository = InMemorySessionRepository()
        let media = MediaStore(root: temp.url.appendingPathComponent("Media", isDirectory: true))
        let doomed = try await storeSession(1, in: repository, media: media, temp: temp)
        let kept = try await storeSession(2, in: repository, media: media, temp: temp)
        let library = SessionLibrary(sessions: repository, media: media)

        let deleted = try await library.delete(sessionID: doomed.id)

        XCTAssertTrue(deleted)
        let remainingSessions = try await repository.allSessions().map(\.id)
        XCTAssertEqual(remainingSessions, [kept.id])
        let remainingFiles = try await media.allFiles()
        XCTAssertEqual(Set(remainingFiles), Set(kept.mediaFiles))
        let deletedAgain = try await library.delete(sessionID: doomed.id)
        XCTAssertFalse(deletedAgain)
    }

    func testRemovingTheVideoKeepsTheResults() async throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let repository = InMemorySessionRepository()
        let media = MediaStore(root: temp.url.appendingPathComponent("Media", isDirectory: true))
        let session = try await storeSession(1, in: repository, media: media, temp: temp)
        let library = SessionLibrary(sessions: repository, media: media)

        try await library.removeVideo(sessionID: session.id)
        try await library.removeVideo(sessionID: session.id)

        let stored = await repository.session(id: session.id)
        XCTAssertNil(stored?.videoFileName)
        XCTAssertEqual(stored?.analysis, session.analysis)
        XCTAssertEqual(stored?.poseTrackFileName, session.poseTrackFileName)
        let videos = try await media.files(of: .video)
        XCTAssertEqual(videos, [])
        do {
            try await library.removeVideo(sessionID: Sample.uuid(77))
            XCTFail("an unknown session must throw")
        } catch {
            XCTAssertEqual(error as? StoreError, .recordNotFound(.session, id: Sample.uuid(77).uuidString))
        }
    }

    /// Rule: an orphan is a media file no stored session refers to, except files of a session still being analysed.
    func testOrphanedMediaIsFoundAndRemovedButFilesOfSessionsInProgressAreLeftAlone() async throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let repository = InMemorySessionRepository()
        let media = MediaStore(root: temp.url.appendingPathComponent("Media", isDirectory: true))
        let kept = try await storeSession(1, in: repository, media: media, temp: temp)
        let orphan = MediaFile(kind: .video, name: try await media.importFile(at: try temp.makeFile(named: "old.mov"), as: .video, sessionID: Sample.uuid(8)))
        let inProgress = MediaFile(kind: .video, name: try await media.importFile(at: try temp.makeFile(named: "new.mov"), as: .video, sessionID: Sample.uuid(9)))
        let library = SessionLibrary(sessions: repository, media: media)

        let unprotected = try await library.orphanedMedia()
        XCTAssertEqual(Set(unprotected), [orphan, inProgress])
        let orphans = try await library.orphanedMedia(inProgressSessionIDs: [Sample.uuid(9)])
        XCTAssertEqual(orphans, [orphan])

        let removed = try await library.removeOrphanedMedia(inProgressSessionIDs: [Sample.uuid(9)])
        XCTAssertEqual(removed, [orphan])
        let files = try await media.allFiles()
        XCTAssertEqual(Set(files), Set(kept.mediaFiles + [inProgress]))
    }
}
