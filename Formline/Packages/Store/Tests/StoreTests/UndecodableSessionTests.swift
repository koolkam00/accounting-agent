import Core
import XCTest
@testable import Store

/// A stored session whose analysis can no longer be decoded (for example after a Core type changed) is left out
/// of lists. It must not lose its video because of that, and it must stay deletable.
final class UndecodableSessionTests: XCTestCase {
    private struct Fixture {
        let repository: ScriptedSessionRepository
        let media: MediaStore
        let library: SessionLibrary
        let readable: StoredSession
        let unreadableID: UUID
        let unreadableFiles: [MediaFile]
        let stray: MediaFile
    }

    private func makeFixture(in temp: TemporaryDirectory) async throws -> Fixture {
        let repository = ScriptedSessionRepository()
        let media = MediaStore(root: temp.url.appendingPathComponent("Media", isDirectory: true))

        var readable = Sample.session(1)
        readable.videoFileName = try await media.importFile(at: try temp.makeFile(named: "ok.mov"), as: .video, sessionID: readable.id)
        await repository.save(readable)

        let unreadableID = Sample.uuid(2)
        let unreadableFiles = [
            MediaFile(kind: .video, name: try await media.importFile(at: try temp.makeFile(named: "old.mov", contents: "precious"), as: .video, sessionID: unreadableID)),
            MediaFile(kind: .poseTrack, name: try await media.savePoseTrack(Sample.poseTrack(), sessionID: unreadableID)),
            MediaFile(kind: .thumbnail, name: try await media.write(Data([7]), as: .thumbnail, sessionID: unreadableID)),
        ]
        await repository.addUndecodableSession(id: unreadableID, mediaFiles: unreadableFiles)

        let stray = MediaFile(kind: .video, name: try await media.importFile(at: try temp.makeFile(named: "stray.mov"), as: .video, sessionID: Sample.uuid(3)))
        return Fixture(repository: repository, media: media, library: SessionLibrary(sessions: repository, media: media),
                       readable: readable, unreadableID: unreadableID, unreadableFiles: unreadableFiles, stray: stray)
    }

    /// Rule: an orphan is a media file no STORED session refers to. A session that is stored but unreadable still
    /// refers to its files.
    func testOrphanSweepKeepsTheMediaOfAStoredSessionThatCannotBeDecoded() async throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let fixture = try await makeFixture(in: temp)
        let listed = await fixture.repository.sessions(matching: .everything).map(\.id)
        XCTAssertEqual(listed, [fixture.readable.id], "the unreadable session is not in any list")
        let counted = await fixture.repository.recordCounts()
        XCTAssertEqual(counted, [.session: 2], "but it is stored")

        let removed = try await fixture.library.removeOrphanedMedia()

        XCTAssertEqual(removed, [fixture.stray], "only the file nothing refers to is an orphan")
        for file in fixture.unreadableFiles {
            XCTAssertTrue(fixture.media.exists(file), "\(file.name) belongs to a stored session and must survive the sweep")
        }
        let video = try await fixture.media.data(for: fixture.unreadableFiles[0])
        XCTAssertEqual(String(decoding: video, as: UTF8.self), "precious")
        XCTAssertTrue(fixture.media.exists(MediaFile(kind: .video, name: try XCTUnwrap(fixture.readable.videoFileName))))
    }

    func testAnUndecodableSessionCanStillBeDeletedTogetherWithItsMedia() async throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let fixture = try await makeFixture(in: temp)
        do {
            _ = try await fixture.repository.session(id: fixture.unreadableID)
            XCTFail("the double must behave like a store with an unreadable row")
        } catch {
            XCTAssertEqual(error as? StoreError, .corruptPayload(.session, id: fixture.unreadableID.uuidString))
        }

        let deleted = try await fixture.library.delete(sessionID: fixture.unreadableID)

        XCTAssertTrue(deleted)
        let counted = await fixture.repository.recordCounts()
        XCTAssertEqual(counted, [.session: 1])
        for file in fixture.unreadableFiles {
            XCTAssertFalse(fixture.media.exists(file), "\(file.name) was left behind")
        }
        let remaining = try await fixture.media.allFiles()
        XCTAssertEqual(Set(remaining), Set(fixture.readable.mediaFiles + [fixture.stray]), "no other session's file is deleted")
        let deletedAgain = try await fixture.library.delete(sessionID: fixture.unreadableID)
        XCTAssertFalse(deletedAgain)
    }

    /// The export manifest counts what is in the export. A session that could not be read is not in
    /// `sessions.json`, so it is not counted there either, while its media (plain files) is still exported.
    func testAnExportCountsOnlyTheSessionsItCouldRead() async throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let fixture = try await makeFixture(in: temp)
        let repositories = RepositorySet(sessions: fixture.repository, shoes: InMemoryShoeRepository(), profile: InMemoryProfileRepository(),
                                         drillProgress: InMemoryDrillProgressRepository(), healthCache: InMemoryHealthCacheRepository(),
                                         painJournal: InMemoryPainJournalRepository(), flags: .defaults)
        let stored = try await StoreInventory.take(repositories: repositories, media: fixture.media)
        XCTAssertEqual(stored.count(of: .session), 2)

        let folder = try await DataExporter(repositories: repositories, media: fixture.media, clock: ManualDateProvider(Sample.date(5000)))
            .export(into: temp.url.appendingPathComponent("Exports", isDirectory: true))

        let decoder = ExportCoding.makeDecoder()
        let sessions = try decoder.decode([StoredSession].self, from: Data(contentsOf: folder.appendingPathComponent(ExportFile.sessions.fileName)))
        let manifest = try decoder.decode(ExportManifest.self, from: Data(contentsOf: folder.appendingPathComponent(ExportFile.manifest.fileName)))
        XCTAssertEqual(sessions, [fixture.readable])
        XCTAssertEqual(manifest.recordCounts["session"], sessions.count, "the manifest must not count a session that is not in the file")
        XCTAssertEqual(manifest.recordCounts["sessionVideo"], 3, "every stored video is copied, whoever owns it")
        XCTAssertEqual(manifest.mediaFileCount, 5)
    }

    /// The references of every implementation are exactly the names stored on the records.
    func testReferencedMediaFilesIsTheUnionOfEveryStoredSessionsFiles() async throws {
        var first = Sample.session(1)
        first.videoFileName = "a.mov"
        first.thumbnailFileName = "a.jpg"
        var archived = Sample.session(2, isArchived: true)
        archived.poseTrackFileName = "b.json"
        let repository = InMemorySessionRepository(sessions: [first, archived, Sample.session(3)])

        let referenced = await repository.referencedMediaFiles()
        XCTAssertEqual(referenced, [MediaFile(kind: .video, name: "a.mov"), MediaFile(kind: .thumbnail, name: "a.jpg"),
                                    MediaFile(kind: .poseTrack, name: "b.json")], "archived sessions refer to their files too")

        await repository.delete(id: first.id)
        let afterDelete = await repository.referencedMediaFiles()
        XCTAssertEqual(afterDelete, [MediaFile(kind: .poseTrack, name: "b.json")])
        let empty = await InMemorySessionRepository().referencedMediaFiles()
        XCTAssertEqual(empty, [])
    }

    /// The stored row gives the same media files as the session it was made from, and still gives them when
    /// its payload is unreadable. This is what the SwiftData repository reads for the orphan sweep.
    func testAStoredRowKnowsItsMediaFilesWithoutItsPayload() throws {
        var session = Sample.session(1)
        session.videoFileName = "v.mov"
        session.poseTrackFileName = "p.json"
        session.thumbnailFileName = "t.jpg"
        var row = try SessionRow(session)
        XCTAssertEqual(row.mediaFiles, session.mediaFiles)

        row.analysisPayload = Data("not json".utf8)
        XCTAssertThrowsError(try row.storedSession())
        XCTAssertEqual(row.mediaFiles, session.mediaFiles)

        row.poseTrackFileName = nil
        XCTAssertEqual(row.mediaFiles, [MediaFile(kind: .video, name: "v.mov"), MediaFile(kind: .thumbnail, name: "t.jpg")])
        XCTAssertEqual(try SessionRow(Sample.session(2)).mediaFiles, [])
    }

    /// Rule: "Personal health information goes first, then media, then the rest." Observed from inside the last
    /// group: when the session records are emptied, the journal, the health cache and the media folder are
    /// already gone.
    func testEraseEmptiesPersonalHealthInformationThenMediaThenTheRest() async throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let sessions = ScriptedSessionRepository()
        await sessions.save(Sample.session(1))
        let health = InMemoryHealthCacheRepository()
        await health.saveDriftReport(Sample.driftReport(1))
        let journal = InMemoryPainJournalRepository()
        await journal.save(Sample.painEntry(1))
        let shoes = InMemoryShoeRepository(shoes: [Sample.shoe(1)])
        let media = MediaStore(root: temp.url.appendingPathComponent("Media", isDirectory: true))
        try await media.write(Data([1]), as: .thumbnail, sessionID: Sample.uuid(1))
        let observed = ObservationLog()
        let mediaRoot = media.root
        await sessions.setOnDeleteAll {
            await observed.record("pain", await journal.recordCounts().values.reduce(0, +))
            await observed.record("health", await health.recordCounts().values.reduce(0, +))
            await observed.record("mediaFolderExists", FileManager.default.fileExists(atPath: mediaRoot.path) ? 1 : 0)
        }
        let repositories = RepositorySet(sessions: sessions, shoes: shoes, profile: InMemoryProfileRepository(),
                                         drillProgress: InMemoryDrillProgressRepository(), healthCache: health,
                                         painJournal: journal, flags: .defaults)

        let report = await DataEraser(repositories: repositories, media: media).eraseEverything()

        XCTAssertTrue(report.isVerifiedEmpty)
        let seen = await observed.values
        XCTAssertEqual(seen, ["pain": 0, "health": 0, "mediaFolderExists": 0])
    }
}

/// What a hook saw, collected for the assertions.
private actor ObservationLog {
    private(set) var values: [String: Int] = [:]

    func record(_ name: String, _ value: Int) {
        values[name] = value
    }
}
