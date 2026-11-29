import Foundation
@testable import Store

/// Everything under a folder, as plain text per relative path: folders, links (with where they point) and files
/// (with their bytes). Two snapshots are equal exactly when nothing was created, changed, moved or deleted.
/// Links are recorded, never followed.
struct DirectorySnapshot: Equatable {
    let entries: [String: String]

    init(of directory: URL) throws {
        var entries: [String: String] = [:]
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: directory.path) else {
            self.entries = [:]
            return
        }
        for relativePath in try fileManager.subpathsOfDirectory(atPath: directory.path) {
            let path = directory.appendingPathComponent(relativePath).path
            let type = try fileManager.attributesOfItem(atPath: path)[.type] as? FileAttributeType
            switch type {
            case FileAttributeType.typeDirectory?:
                entries[relativePath] = "folder"
            case FileAttributeType.typeSymbolicLink?:
                entries[relativePath] = "link -> " + (try fileManager.destinationOfSymbolicLink(atPath: path))
            default:
                let data = try Data(contentsOf: URL(fileURLWithPath: path))
                entries[relativePath] = "file " + data.map { String($0, radix: 16) }.joined(separator: ".")
            }
        }
        self.entries = entries
    }

    var paths: Set<String> { Set(entries.keys) }

    /// Relative paths of the plain files, sorted.
    var filePaths: [String] {
        entries.filter { $0.value.hasPrefix("file ") }.keys.sorted()
    }
}

/// A sandbox for containment tests:
///
///     <root>/Storage/Media      the media root handed to `MediaStore`
///     <root>/Storage/Neighbour  a sibling of the media root that Store must never touch
///     <root>/Outside            files Store was never told about
///     <root>/Exports            the folder exports are written into
struct StorageSandbox {
    static let secret = "OUTSIDE-SECRET-7f3a"

    let temp: TemporaryDirectory
    let mediaRoot: URL
    let neighbour: URL
    let outside: URL
    let exports: URL

    init() throws {
        temp = try TemporaryDirectory()
        let storage = temp.url.appendingPathComponent("Storage", isDirectory: true)
        mediaRoot = storage.appendingPathComponent("Media", isDirectory: true)
        neighbour = storage.appendingPathComponent("Neighbour", isDirectory: true)
        outside = temp.url.appendingPathComponent("Outside", isDirectory: true)
        exports = temp.url.appendingPathComponent("Exports", isDirectory: true)
        for folder in [neighbour, outside, outside.appendingPathComponent("Folder", isDirectory: true)] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: nil)
        }
        try Data(Self.secret.utf8).write(to: outside.appendingPathComponent("secret.txt"))
        try Data(Self.secret.utf8).write(to: outside.appendingPathComponent("Folder/inner.txt"))
        try Data("neighbour".utf8).write(to: neighbour.appendingPathComponent("keep.txt"))
        try Data("beside the media folder".utf8).write(to: storage.appendingPathComponent("beside.txt"))
    }

    /// Plants things inside the media folder that try to lead out of it: a link to an outside file, a link to an
    /// outside folder, and a sub-folder. The media folders must already exist.
    func plantLinksAndFolders(in media: MediaStore) throws {
        let videos = media.directory(for: .video)
        let fileManager = FileManager.default
        try fileManager.createSymbolicLink(at: videos.appendingPathComponent("linked-file.mov"),
                                           withDestinationURL: outside.appendingPathComponent("secret.txt"))
        try fileManager.createSymbolicLink(at: videos.appendingPathComponent("linked-folder"),
                                           withDestinationURL: outside.appendingPathComponent("Folder", isDirectory: true))
        let nested = videos.appendingPathComponent("nested.mov", isDirectory: true)
        try fileManager.createDirectory(at: nested, withIntermediateDirectories: true, attributes: nil)
        try Data("inside a folder".utf8).write(to: nested.appendingPathComponent("inner.bin"))
    }

    /// Snapshot of everything Store has no business changing: all of the sandbox except the media folder and
    /// the exports folder.
    func untouchableSnapshot() throws -> [String: String] {
        try DirectorySnapshot(of: temp.url).entries.filter { entry in
            !entry.key.hasPrefix("Storage/Media") && !entry.key.hasPrefix("Exports")
        }
    }

    func remove() {
        temp.remove()
    }
}
