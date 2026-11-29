import Core
import XCTest
@testable import Store

final class MediaStoreTests: XCTestCase {
    private func makeStore(in temp: TemporaryDirectory) -> MediaStore {
        MediaStore(root: temp.url.appendingPathComponent("Media", isDirectory: true))
    }

    func testImportMovesTheFileInAndNamesItAfterItsSession() async throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let store = makeStore(in: temp)
        let source = try temp.makeFile(named: "IMG_0042.MOV", contents: "0123456789")

        let name = try await store.importFile(at: source, as: .video, sessionID: Sample.uuid(1))

        XCTAssertEqual(name, "\(Sample.uuid(1).uuidString).mov")
        XCTAssertFalse(FileManager.default.fileExists(atPath: source.path), "move takes the file")
        let url = try store.url(for: name, kind: .video)
        XCTAssertEqual(url.path, temp.url.appendingPathComponent("Media/Videos/\(name)").path)
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "0123456789")
        XCTAssertTrue(store.exists(MediaFile(kind: .video, name: name)))
    }

    func testImportByCopyLeavesTheOriginalInPlace() async throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let store = makeStore(in: temp)
        let source = try temp.makeFile(named: "picked.mp4")

        let name = try await store.importFile(at: source, as: .video, sessionID: Sample.uuid(2), mode: .copy)

        XCTAssertEqual(name, "\(Sample.uuid(2).uuidString).mp4")
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path))
        XCTAssertTrue(store.exists(MediaFile(kind: .video, name: name)))
    }

    func testImportingAgainForTheSameSessionReplacesTheFile() async throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let store = makeStore(in: temp)
        let first = try await store.importFile(at: try temp.makeFile(named: "take1.mov", contents: "one"), as: .video, sessionID: Sample.uuid(1))
        let second = try await store.importFile(at: try temp.makeFile(named: "take2.mov", contents: "two!"), as: .video, sessionID: Sample.uuid(1))

        XCTAssertEqual(first, second)
        let data = try await store.data(for: MediaFile(kind: .video, name: second))
        XCTAssertEqual(String(decoding: data, as: UTF8.self), "two!")
        let files = try await store.allFiles()
        XCTAssertEqual(files.count, 1)
    }

    func testImportOfAMissingFileThrowsFileNotFound() async throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let store = makeStore(in: temp)
        do {
            _ = try await store.importFile(at: temp.url.appendingPathComponent("nope.mov"), as: .video, sessionID: Sample.uuid(1))
            XCTFail("importing a missing file must throw")
        } catch {
            XCTAssertEqual(error as? StoreError, .fileNotFound("nope.mov"))
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.root.path), "a failed import creates nothing")
    }

    func testSimulatedClipKeepsItsCompoundExtensionAndOddExtensionsFallBackToTheDefault() async throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let store = makeStore(in: temp)
        let clip = try await store.importFile(at: try temp.makeFile(named: "run.FormlineClip.json"), as: .video, sessionID: Sample.uuid(1))
        XCTAssertEqual(clip, "\(Sample.uuid(1).uuidString).formlineclip.json")
        let odd = try await store.importFile(at: try temp.makeFile(named: "weird.m$v"), as: .video, sessionID: Sample.uuid(2))
        XCTAssertEqual(odd, "\(Sample.uuid(2).uuidString).mov")
        let bare = try await store.importFile(at: try temp.makeFile(named: "noextension"), as: .thumbnail, sessionID: Sample.uuid(3))
        XCTAssertEqual(bare, "\(Sample.uuid(3).uuidString).jpg")

        XCTAssertEqual(MediaFileNaming.sessionID(ofFileNamed: clip), Sample.uuid(1))
        XCTAssertNil(MediaFileNaming.sessionID(ofFileNamed: "holiday.mov"))
    }

    func testNamesThatWouldLeaveTheFolderAreRejected() async throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let store = makeStore(in: temp)
        for name in ["", ".", "..", "../secret.mov", "a/b.mov", ".hidden", "back\\slash"] {
            XCTAssertThrowsError(try store.url(for: name, kind: .video), "\(name) must be rejected") { error in
                XCTAssertEqual(error as? StoreError, .invalidFileName(name))
            }
            XCTAssertFalse(store.exists(MediaFile(kind: .video, name: name)))
        }
        do {
            _ = try await store.delete(MediaFile(kind: .video, name: "../secret.mov"))
            XCTFail("delete must reject the name")
        } catch {
            XCTAssertEqual(error as? StoreError, .invalidFileName("../secret.mov"))
        }
    }

    func testPoseTrackSidecarRoundTripsAsJSON() async throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let store = makeStore(in: temp)
        let track = Sample.poseTrack()

        let name = try await store.savePoseTrack(track, sessionID: Sample.uuid(1))

        XCTAssertEqual(name, "\(Sample.uuid(1).uuidString).json")
        let loaded = try await store.loadPoseTrack(named: name)
        XCTAssertEqual(loaded, track)
        let raw = try await store.data(for: MediaFile(kind: .poseTrack, name: name))
        XCTAssertNotNil(try JSONSerialization.jsonObject(with: raw) as? [String: Any], "the sidecar is plain JSON")
        do {
            _ = try await store.loadPoseTrack(named: "missing.json")
            XCTFail("a missing sidecar must throw")
        } catch {
            XCTAssertEqual(error as? StoreError, .fileNotFound("missing.json"))
        }
    }

    func testWriteStoresThumbnailsAndSanitisesTheExtension() async throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let store = makeStore(in: temp)
        let png = try await store.write(Data([1, 2, 3]), as: .thumbnail, sessionID: Sample.uuid(1), fileExtension: ".PNG")
        XCTAssertEqual(png, "\(Sample.uuid(1).uuidString).png")
        let fallback = try await store.write(Data([4]), as: .thumbnail, sessionID: Sample.uuid(2), fileExtension: "../x")
        XCTAssertEqual(fallback, "\(Sample.uuid(2).uuidString).jpg")
        let data = try await store.data(for: MediaFile(kind: .thumbnail, name: png))
        XCTAssertEqual(data, Data([1, 2, 3]))
    }

    func testDeleteRemovesOneFileAndReportsWhetherItExisted() async throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let store = makeStore(in: temp)
        let name = try await store.importFile(at: try temp.makeFile(named: "a.mov"), as: .video, sessionID: Sample.uuid(1))
        let file = MediaFile(kind: .video, name: name)

        let removed = try await store.delete(file)
        XCTAssertTrue(removed)
        XCTAssertFalse(store.exists(file))
        let removedAgain = try await store.delete(file)
        XCTAssertFalse(removedAgain)
    }

    func testTotalSizeIsTheSumOfAllMediaFiles() async throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let store = makeStore(in: temp)
        let emptySize = try await store.totalSizeBytes()
        XCTAssertEqual(emptySize, 0, "no folder yet")

        try await store.importFile(at: try temp.makeFile(named: "a.mov", contents: String(repeating: "v", count: 1000)), as: .video, sessionID: Sample.uuid(1))
        try await store.write(Data(repeating: 7, count: 250), as: .thumbnail, sessionID: Sample.uuid(1))
        try await store.write(Data(repeating: 9, count: 50), as: .poseTrack, sessionID: Sample.uuid(1))

        let size = try await store.totalSizeBytes()
        XCTAssertEqual(size, 1300)
    }

    func testListsFilesAndFindsOrphans() async throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let store = makeStore(in: temp)
        var kept = Sample.session(1)
        kept.videoFileName = try await store.importFile(at: try temp.makeFile(named: "kept.mov"), as: .video, sessionID: kept.id)
        kept.poseTrackFileName = try await store.savePoseTrack(Sample.poseTrack(), sessionID: kept.id)
        kept.thumbnailFileName = try await store.write(Data([1]), as: .thumbnail, sessionID: kept.id)
        let strayVideo = try await store.importFile(at: try temp.makeFile(named: "stray.mov"), as: .video, sessionID: Sample.uuid(2))
        let strayThumbnail = try await store.write(Data([2]), as: .thumbnail, sessionID: Sample.uuid(2))
        try Data("x".utf8).write(to: store.directory(for: .video).appendingPathComponent(".DS_Store"))

        let all = try await store.allFiles()
        XCTAssertEqual(all.count, 5, "hidden files are not media")
        XCTAssertEqual(all, all.sorted())
        let orphans = try await store.orphans(referenced: Set(kept.mediaFiles))
        XCTAssertEqual(orphans, [MediaFile(kind: .thumbnail, name: strayThumbnail), MediaFile(kind: .video, name: strayVideo)])
        let noOrphans = try await store.orphans(referenced: Set(all))
        XCTAssertEqual(noOrphans, [])
        let counts = try await store.recordCounts()
        XCTAssertEqual(counts, [.sessionVideo: 2, .poseTrack: 1])
    }

    func testDeleteAllRemovesTheWholeMediaFolderAndTheStoreStaysUsable() async throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let store = makeStore(in: temp)
        try await store.importFile(at: try temp.makeFile(named: "a.mov"), as: .video, sessionID: Sample.uuid(1))
        try await store.write(Data([1]), as: .thumbnail, sessionID: Sample.uuid(1))

        try await store.deleteAll()

        XCTAssertFalse(FileManager.default.fileExists(atPath: store.root.path))
        let files = try await store.allFiles()
        XCTAssertEqual(files, [])
        let counts = try await store.recordCounts()
        XCTAssertEqual(counts, [.sessionVideo: 0, .poseTrack: 0])
        try await store.deleteAll()

        let name = try await store.write(Data([2]), as: .thumbnail, sessionID: Sample.uuid(3))
        XCTAssertTrue(store.exists(MediaFile(kind: .thumbnail, name: name)), "folders are recreated on the next write")
    }

    func testCopyAllCopiesEveryFileIntoPerKindFolders() async throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let store = makeStore(in: temp)
        let video = try await store.importFile(at: try temp.makeFile(named: "a.mov", contents: "video"), as: .video, sessionID: Sample.uuid(1))
        let track = try await store.savePoseTrack(Sample.poseTrack(), sessionID: Sample.uuid(1))
        let destination = temp.url.appendingPathComponent("Copy", isDirectory: true)

        let copied = try await store.copyAll(to: destination)

        XCTAssertEqual(copied, 2)
        XCTAssertEqual(try String(contentsOf: destination.appendingPathComponent("Videos/\(video)"), encoding: .utf8), "video")
        XCTAssertTrue(FileManager.default.fileExists(atPath: destination.appendingPathComponent("PoseTracks/\(track)").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: destination.appendingPathComponent("Thumbnails").path))
        XCTAssertTrue(store.exists(MediaFile(kind: .video, name: video)), "the originals stay")
    }

    /// Assumption recorded in assumptions/Store.md: media is protected and kept out of backups by default.
    func testPrivacyDefaultsOfTheMediaFolder() {
        let configuration = MediaStoreConfiguration()
        XCTAssertTrue(configuration.excludesFromBackup)
        XCTAssertEqual(configuration.protection, .completeUnlessOpen)
        XCTAssertEqual(MediaKind.thumbnail.recordKind, .sessionVideo)
        XCTAssertEqual(MediaKind.video.recordKind, .sessionVideo)
        XCTAssertEqual(MediaKind.poseTrack.recordKind, .poseTrack)
    }

    func testTemporaryDirectoriesAreRemovedByTheTestsThatMakeThem() throws {
        let temp = try TemporaryDirectory()
        XCTAssertTrue(temp.exists)
        _ = try temp.makeFile(named: "a.mov")
        temp.remove()
        XCTAssertFalse(temp.exists)
    }
}
