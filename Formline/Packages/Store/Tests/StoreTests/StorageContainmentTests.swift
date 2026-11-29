import Core
import XCTest
@testable import Store

/// Rules: the exporter never writes outside the folder it creates, and the eraser never deletes outside the
/// roots it was given. Checked by comparing byte-for-byte snapshots of everything else before and after.
final class StorageContainmentTests: XCTestCase {
    /// A stored session whose file names try to climb out of the media folder, next to an ordinary one.
    private func fill(_ repositories: RepositorySet, _ media: MediaStore, _ sandbox: StorageSandbox) async throws -> StoredSession {
        var honest = Sample.session(1, note: "ordinary")
        honest.videoFileName = try await media.importFile(at: try sandbox.temp.makeFile(named: "a.mov", contents: "video-bytes"), as: .video, sessionID: honest.id)
        honest.poseTrackFileName = try await media.savePoseTrack(Sample.poseTrack(), sessionID: honest.id)
        honest.thumbnailFileName = try await media.write(Data([9, 9]), as: .thumbnail, sessionID: honest.id)
        try await repositories.sessions.save(honest)

        var hostile = Sample.session(2, note: "../../Outside/secret.txt")
        hostile.videoFileName = "../../Outside/secret.txt"
        hostile.poseTrackFileName = "../../../Outside/Folder/inner.txt"
        hostile.thumbnailFileName = "/etc/hosts"
        try await repositories.sessions.save(hostile)

        try await repositories.shoes.save(Sample.shoe(1))
        try await repositories.healthCache.saveDriftReport(Sample.driftReport(1))
        try await repositories.painJournal.save(Sample.painEntry(1))
        try sandbox.plantLinksAndFolders(in: media)
        return honest
    }

    func testExportWritesOnlyInsideTheFolderItCreates() async throws {
        let sandbox = try StorageSandbox()
        defer { sandbox.remove() }
        let repositories = RepositorySet.inMemory(flags: Sample.painFlags)
        let media = MediaStore(root: sandbox.mediaRoot)
        let honest = try await fill(repositories, media, sandbox)
        let everythingBefore = try DirectorySnapshot(of: sandbox.temp.url)

        let folder = try await DataExporter(repositories: repositories, media: media, clock: ManualDateProvider(Sample.date(5000)))
            .export(into: sandbox.exports)

        let everythingAfter = try DirectorySnapshot(of: sandbox.temp.url)
        for (path, content) in everythingBefore.entries {
            XCTAssertEqual(everythingAfter.entries[path], content, "\(path) was changed or removed by the export")
        }
        let created = everythingAfter.paths.subtracting(everythingBefore.paths)
        let exportPrefix = "Exports/" + folder.lastPathComponent
        for path in created where path != "Exports" {
            XCTAssertTrue(path == exportPrefix || path.hasPrefix(exportPrefix + "/"), "\(path) was written outside the export folder")
        }
        XCTAssertTrue(created.contains(exportPrefix + "/" + ExportFile.manifest.fileName))

        // What went into the export's media folder: the three stored files and nothing the links pointed at.
        let exported = try DirectorySnapshot(of: folder.appendingPathComponent(ExportFile.mediaDirectoryName, isDirectory: true))
        XCTAssertEqual(exported.filePaths, honest.mediaFiles.map { "\($0.kind.directoryName)/\($0.name)" }.sorted())
        XCTAssertEqual(exported.paths.subtracting(exported.filePaths), ["PoseTracks", "Thumbnails", "Videos"], "no link and no sub-folder is copied")
        for (path, content) in try DirectorySnapshot(of: folder).entries where content.hasPrefix("file ") {
            let bytes = try Data(contentsOf: folder.appendingPathComponent(path))
            XCTAssertNil(bytes.range(of: Data(StorageSandbox.secret.utf8)), "\(path) contains a file from outside the stores")
        }
    }

    func testEraseDeletesTheMediaFolderAndNothingBesideOrBehindIt() async throws {
        let sandbox = try StorageSandbox()
        defer { sandbox.remove() }
        let repositories = RepositorySet.inMemory(flags: Sample.painFlags)
        let media = MediaStore(root: sandbox.mediaRoot)
        _ = try await fill(repositories, media, sandbox)
        let untouchable = try sandbox.untouchableSnapshot()
        XCTAssertGreaterThanOrEqual(untouchable.count, 6, "the sandbox holds files beside and outside the media folder")

        let report = await DataEraser(repositories: repositories, media: media).eraseEverything()

        XCTAssertTrue(report.isVerifiedEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: sandbox.mediaRoot.path), "the media folder is gone")
        XCTAssertEqual(try sandbox.untouchableSnapshot(), untouchable, "erase touched something outside the media folder")
        XCTAssertEqual(try String(contentsOf: sandbox.outside.appendingPathComponent("secret.txt"), encoding: .utf8), StorageSandbox.secret,
                       "a link inside the media folder must be removed, not followed")
        XCTAssertEqual(try String(contentsOf: sandbox.outside.appendingPathComponent("Folder/inner.txt"), encoding: .utf8), StorageSandbox.secret)
    }

    /// Deleting a session whose stored file names point outside the media folder deletes the record and its
    /// real files, and nothing outside.
    func testDeletingASessionNeverFollowsAFileNameOutOfTheMediaFolder() async throws {
        let sandbox = try StorageSandbox()
        defer { sandbox.remove() }
        let repositories = RepositorySet.inMemory(flags: Sample.painFlags)
        let media = MediaStore(root: sandbox.mediaRoot)
        let honest = try await fill(repositories, media, sandbox)
        let untouchable = try sandbox.untouchableSnapshot()
        let library = SessionLibrary(sessions: repositories.sessions, media: media)

        let deleted = try await library.delete(sessionID: Sample.uuid(2))

        XCTAssertTrue(deleted)
        let remaining = try await repositories.sessions.allSessions().map(\.id)
        XCTAssertEqual(remaining, [honest.id])
        XCTAssertEqual(try sandbox.untouchableSnapshot(), untouchable)
        let files = try await media.allFiles()
        XCTAssertEqual(Set(files), Set(honest.mediaFiles), "the other session keeps its media")

        // The orphan sweep leaves links and sub-folders alone: they are not media files.
        let orphans = try await library.removeOrphanedMedia()
        XCTAssertEqual(orphans, [])
        XCTAssertEqual(try sandbox.untouchableSnapshot(), untouchable)
    }

    /// Every accepted file name resolves to a direct child of its kind's folder; everything else is refused.
    func testAnAcceptedMediaNameAlwaysResolvesToADirectChildOfItsFolder() throws {
        let sandbox = try StorageSandbox()
        defer { sandbox.remove() }
        let media = MediaStore(root: sandbox.mediaRoot)
        let fragments = ["", ".", "..", "/", "\\", "a", "clip.mov", "\0", " ", "~", "%2e%2e", "..%2f", "é", "Videos", "\n"]
        var accepted = 0
        var refused = 0
        for first in fragments {
            for second in fragments {
                for third in ["", "/", ".."] {
                    let name = first + second + third
                    for kind in MediaKind.allCases {
                        guard let url = try? media.url(for: name, kind: kind) else {
                            refused += 1
                            continue
                        }
                        accepted += 1
                        XCTAssertEqual(url.deletingLastPathComponent().standardizedFileURL.path, media.directory(for: kind).standardizedFileURL.path, "\(name.debugDescription)")
                        XCTAssertEqual(url.standardizedFileURL.lastPathComponent, name, "\(name.debugDescription)")
                        XCTAssertTrue(url.standardizedFileURL.path.hasPrefix(sandbox.mediaRoot.standardizedFileURL.path + "/"), "\(name.debugDescription)")
                    }
                }
            }
        }
        XCTAssertGreaterThan(accepted, 100)
        XCTAssertGreaterThan(refused, 500)
    }
}
