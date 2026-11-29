import Core
import XCTest
@testable import Store

/// Edge cases of the media folder: things that are not plain files, and many callers at once.
final class MediaStoreHardeningTests: XCTestCase {
    /// Rule: only plain files are media. Links and sub-folders inside a media folder are not listed, counted,
    /// measured, copied or swept.
    func testLinksAndSubFoldersAreNotMedia() async throws {
        let sandbox = try StorageSandbox()
        defer { sandbox.remove() }
        let media = MediaStore(root: sandbox.mediaRoot)
        let video = MediaFile(kind: .video, name: try await media.importFile(at: try sandbox.temp.makeFile(named: "a.mov", contents: "12345"), as: .video, sessionID: Sample.uuid(1)))
        try sandbox.plantLinksAndFolders(in: media)
        let onDisk = try FileManager.default.contentsOfDirectory(atPath: media.directory(for: .video).path).sorted()
        XCTAssertEqual(onDisk, [video.name, "linked-file.mov", "linked-folder", "nested.mov"].sorted(), "the planted items are really there")

        let listed = try await media.files(of: .video)
        XCTAssertEqual(listed, [video])
        let all = try await media.allFiles()
        XCTAssertEqual(all, [video])
        let counts = try await media.recordCounts()
        XCTAssertEqual(counts, [.sessionVideo: 1, .poseTrack: 0])
        let size = try await media.totalSizeBytes()
        XCTAssertEqual(size, 5)
        let orphans = try await media.orphans(referenced: [])
        XCTAssertEqual(orphans, [video])

        let copied = try await media.copyAll(to: sandbox.exports)
        XCTAssertEqual(copied, 1)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: sandbox.exports.appendingPathComponent("Videos").path), [video.name])
    }

    func testImportingAFolderIsRefusedAndCreatesNothing() async throws {
        let sandbox = try StorageSandbox()
        defer { sandbox.remove() }
        let media = MediaStore(root: sandbox.mediaRoot)
        let folder = sandbox.outside.appendingPathComponent("Folder", isDirectory: true)
        for mode in MediaImportMode.allCases {
            do {
                _ = try await media.importFile(at: folder, as: .video, sessionID: Sample.uuid(1), mode: mode)
                XCTFail("a folder is not a clip")
            } catch {
                XCTAssertEqual(error as? StoreError, .fileNotFound("Folder"))
            }
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: sandbox.mediaRoot.path), "a refused import creates nothing")
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent("inner.txt").path), "and takes nothing")
    }

    /// A link to a clip is followed once, at import: what is stored is the clip itself, a plain file.
    func testImportingThroughALinkStoresThePlainFile() async throws {
        let sandbox = try StorageSandbox()
        defer { sandbox.remove() }
        let media = MediaStore(root: sandbox.mediaRoot)
        let target = try sandbox.temp.makeFile(named: "real.mov", contents: "real-bytes")
        let link = sandbox.outside.appendingPathComponent("picked.mov")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        let dangling = sandbox.outside.appendingPathComponent("dangling.mov")
        try FileManager.default.createSymbolicLink(at: dangling, withDestinationURL: sandbox.outside.appendingPathComponent("gone.mov"))

        let name = try await media.importFile(at: link, as: .video, sessionID: Sample.uuid(1), mode: .copy)

        let stored = MediaFile(kind: .video, name: name)
        let listed = try await media.files(of: .video)
        XCTAssertEqual(listed, [stored], "the stored item is a plain file, so it is listed")
        let data = try await media.data(for: stored)
        XCTAssertEqual(String(decoding: data, as: UTF8.self), "real-bytes")
        XCTAssertTrue(FileManager.default.fileExists(atPath: target.path), "copy leaves the original")
        do {
            _ = try await media.importFile(at: dangling, as: .video, sessionID: Sample.uuid(2))
            XCTFail("a link to nothing cannot be imported")
        } catch {
            XCTAssertEqual(error as? StoreError, .fileNotFound("dangling.mov"))
        }
    }

    /// Importing a stored file onto itself changes nothing, however the path is spelled.
    func testImportingAStoredFileOntoItselfIsANoOp() async throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let media = MediaStore(root: temp.url.appendingPathComponent("Media", isDirectory: true))
        let name = try await media.importFile(at: try temp.makeFile(named: "a.mov", contents: "kept"), as: .video, sessionID: Sample.uuid(1))
        try await media.savePoseTrack(Sample.poseTrack(), sessionID: Sample.uuid(1))   // so that the PoseTracks folder exists
        let direct = try media.url(for: name, kind: .video)
        let roundabout = media.root.appendingPathComponent("PoseTracks/../Videos/./\(name)")

        for source in [direct, roundabout] {
            for mode in MediaImportMode.allCases {
                let again = try await media.importFile(at: source, as: .video, sessionID: Sample.uuid(1), mode: mode)
                XCTAssertEqual(again, name)
                XCTAssertEqual(try String(contentsOf: direct, encoding: .utf8), "kept", "the stored clip must survive being imported onto itself")
            }
        }

        // A second name for the very same file on disk (a hard link) is recognised too, whatever its path.
        let secondName = temp.url.appendingPathComponent("same-file.mov")
        try FileManager.default.linkItem(at: direct, to: secondName)
        let viaLink = try await media.importFile(at: secondName, as: .video, sessionID: Sample.uuid(1), mode: .copy)
        XCTAssertEqual(viaLink, name)
        XCTAssertEqual(try String(contentsOf: direct, encoding: .utf8), "kept")
        let videos = try await media.files(of: .video)
        XCTAssertEqual(videos.count, 1)
    }

    /// The store is an actor: many writers and readers at once leave exactly one file per session and no
    /// half-written ones.
    func testManyConcurrentWritersAndReadersLeaveOneWholeFilePerSession() async throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let media = MediaStore(root: temp.url.appendingPathComponent("Media", isDirectory: true))
        let sessionCount = 40

        try await withThrowingTaskGroup(of: Void.self) { group in
            for number in 1...sessionCount {
                group.addTask {
                    let payload = Data(repeating: UInt8(number), count: 1000 + number)
                    try await media.write(payload, as: .thumbnail, sessionID: Sample.uuid(number))
                    try await media.write(payload, as: .thumbnail, sessionID: Sample.uuid(number))
                    try await media.savePoseTrack(Sample.poseTrack(), sessionID: Sample.uuid(number))
                }
                group.addTask {
                    _ = try await media.allFiles()
                    _ = try await media.totalSizeBytes()
                }
            }
            try await group.waitForAll()
        }

        let thumbnails = try await media.files(of: .thumbnail)
        XCTAssertEqual(thumbnails.count, sessionCount)
        let sidecars = try await media.files(of: .poseTrack)
        XCTAssertEqual(sidecars.count, sessionCount)
        for number in 1...sessionCount {
            let data = try await media.data(for: MediaFile(kind: .thumbnail, name: "\(Sample.uuid(number).uuidString).jpg"))
            XCTAssertEqual(data, Data(repeating: UInt8(number), count: 1000 + number))
        }
        let hidden = try FileManager.default.contentsOfDirectory(atPath: media.directory(for: .thumbnail).path).filter { $0.hasPrefix(".") }
        XCTAssertEqual(hidden, [], "no temporary file of an atomic write is left behind")
    }
}
