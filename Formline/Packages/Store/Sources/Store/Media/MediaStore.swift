import Core
import Foundation

/// The media folder: videos, pose-track sidecars (JSON) and thumbnails as plain files under one injected root.
/// Sessions refer to their media by file name only; this store owns the folder layout.
///
/// Holds `RecordKind.sessionVideo` and `RecordKind.poseTrack`. Pure `FileManager`. On iOS the folders and files
/// additionally get a data-protection class and the root is kept out of device backups (`MediaStoreConfiguration`).
public actor MediaStore: RecordHolding {
    /// Videos and pose tracks are held by the `.media` repository.
    public static var repositoryKind: RepositoryKind { .media }

    /// The media folder. Give the store a folder of its own: `deleteAll()` deletes it whole.
    public nonisolated let root: URL
    /// The privacy settings applied to the folders and files (on iOS).
    public nonisolated let configuration: MediaStoreConfiguration
    private var preparedKinds: Set<MediaKind> = []
    private let log = Log(category: "MediaStore")

    /// Nothing is created on disk until the first file is stored.
    /// - Parameters:
    ///   - root: A folder used for nothing but this store's media (`StoreFileLayout.mediaRoot` on device).
    ///   - configuration: Data protection and backup exclusion; the defaults are the private choice.
    public init(root: URL, configuration: MediaStoreConfiguration = MediaStoreConfiguration()) {
        self.root = root
        self.configuration = configuration
    }

    // MARK: Locating

    /// Where a media file lives. Does not check that it exists. Throws `StoreError.invalidFileName` for a name
    /// that is empty, hidden or contains a path separator.
    public nonisolated func url(for name: String, kind: MediaKind) throws -> URL {
        guard MediaFileNaming.isValid(name) else { throw StoreError.invalidFileName(name) }
        return directory(for: kind).appendingPathComponent(name, isDirectory: false)
    }

    /// Where a media file lives; see `url(for:kind:)`.
    public nonisolated func url(for file: MediaFile) throws -> URL {
        try url(for: file.name, kind: file.kind)
    }

    /// The folder of one kind of media, directly under `root`.
    public nonisolated func directory(for kind: MediaKind) -> URL {
        root.appendingPathComponent(kind.directoryName, isDirectory: true)
    }

    /// True when the file is stored. False for a name the store would reject.
    public nonisolated func exists(_ file: MediaFile) -> Bool {
        guard let url = try? url(for: file) else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }

    // MARK: Adding

    /// Moves or copies a file into the store and returns its new name, `<session id>.<extension>`.
    /// A file already stored for the same session and kind under that name is replaced.
    /// Throws `StoreError.fileNotFound` when `source` does not exist or is not a plain file.
    @discardableResult
    public func importFile(at source: URL, as kind: MediaKind, sessionID: UUID, mode: MediaImportMode = .move) throws -> String {
        let fileManager = FileManager.default
        // A clip is one plain file. A missing source, a folder or a dangling link is refused before anything is
        // created or replaced. A link to a file is followed first, so the file itself is stored, never a link.
        let file = source.resolvingSymlinksInPath()
        guard fileManager.fileExists(atPath: file.path), Self.isRegularFile(file) else {
            throw StoreError.fileNotFound(source.lastPathComponent)
        }
        let name = MediaFileNaming.fileName(sessionID: sessionID, kind: kind, sourceName: source.lastPathComponent)
        let destination = try prepareDirectory(for: kind).appendingPathComponent(name, isDirectory: false)
        // Importing a stored file onto itself must change nothing; removing the "old" copy first would lose the clip.
        if file.path == destination.resolvingSymlinksInPath().path || Self.isSameFile(file, destination) { return name }
        if fileManager.fileExists(atPath: destination.path) {
            try fileManager.removeItem(at: destination)
        }
        switch mode {
        case .move: try fileManager.moveItem(at: file, to: destination)
        case .copy: try fileManager.copyItem(at: file, to: destination)
        }
        applyProtection(to: destination)
        return name
    }

    /// Writes data as a media file of the session and returns its name. Replaces an existing file of that name.
    @discardableResult
    public func write(_ data: Data, as kind: MediaKind, sessionID: UUID, fileExtension: String? = nil) throws -> String {
        let chosenExtension = fileExtension.flatMap(MediaFileNaming.sanitized) ?? kind.defaultFileExtension
        let name = "\(sessionID.uuidString).\(chosenExtension)"
        let destination = try prepareDirectory(for: kind).appendingPathComponent(name, isDirectory: false)
        try data.write(to: destination, options: FileSecurity.writingOptions(for: configuration.protection))
        return name
    }

    /// Saves the pose track of a session as its JSON sidecar and returns the file name.
    @discardableResult
    public func savePoseTrack(_ track: PoseTrack, sessionID: UUID) throws -> String {
        try write(try JSONEncoder().encode(track), as: .poseTrack, sessionID: sessionID, fileExtension: "json")
    }

    // MARK: Reading

    /// The contents of a stored file. Throws `StoreError.fileNotFound` when it is not stored.
    public func data(for file: MediaFile) throws -> Data {
        let url = try url(for: file)
        guard FileManager.default.fileExists(atPath: url.path) else { throw StoreError.fileNotFound(file.name) }
        return try Data(contentsOf: url)
    }

    /// Reads a pose-track sidecar written by `savePoseTrack`. Throws `StoreError.fileNotFound` when it is
    /// not stored, or a decoding error when the file is not a pose track.
    public func loadPoseTrack(named name: String) throws -> PoseTrack {
        try JSONDecoder().decode(PoseTrack.self, from: try data(for: MediaFile(kind: .poseTrack, name: name)))
    }

    // MARK: Listing

    /// Files of one kind, ordered by name. Only regular files count as media: hidden files, sub-folders and
    /// symbolic links are ignored, so listing, counting, exporting and the orphan sweep never follow a link
    /// out of the media folder.
    public func files(of kind: MediaKind) throws -> [MediaFile] {
        let directory = directory(for: kind)
        guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(atPath: directory.path)
            .filter { MediaFileNaming.isValid($0) && Self.isRegularFile(directory.appendingPathComponent($0, isDirectory: false)) }
            .sorted()
            .map { MediaFile(kind: kind, name: $0) }
    }

    /// Every media file of every kind, ordered by folder and then by name.
    public func allFiles() throws -> [MediaFile] {
        try MediaKind.allCases.flatMap { try files(of: $0) }.sorted()
    }

    /// Stored files that nothing refers to any more. Pass every file the stored sessions refer to
    /// (`StoredSession.mediaFiles`), plus the files of any session that is still being analysed.
    public func orphans(referenced: Set<MediaFile>) throws -> [MediaFile] {
        try allFiles().filter { !referenced.contains($0) }
    }

    /// Bytes used by all media files.
    public func totalSizeBytes() throws -> Int64 {
        try allFiles().reduce(Int64(0)) { total, file in
            let attributes = try FileManager.default.attributesOfItem(atPath: try url(for: file).path)
            return total + ((attributes[.size] as? NSNumber)?.int64Value ?? 0)
        }
    }

    // MARK: Removing

    /// Deletes one file. Returns false when it was not there.
    @discardableResult
    public func delete(_ file: MediaFile) throws -> Bool {
        let url = try url(for: file)
        guard FileManager.default.fileExists(atPath: url.path) else { return false }
        try FileManager.default.removeItem(at: url)
        return true
    }

    /// Deletes several files and returns how many existed.
    @discardableResult
    public func delete(_ files: [MediaFile]) throws -> Int {
        try files.reduce(0) { count, file in try delete(file) ? count + 1 : count }
    }

    /// Deletes the whole media folder, including anything in it this store did not put there.
    public func deleteAll() throws {
        preparedKinds.removeAll()
        guard FileManager.default.fileExists(atPath: root.path) else { return }
        try FileManager.default.removeItem(at: root)
    }

    /// Videos count as `sessionVideo` and sidecars as `poseTrack`. Thumbnails have no record kind of their
    /// own; `StoreInventory.mediaFileCount` includes them.
    public func recordCounts() throws -> [RecordKind: Int] {
        [.sessionVideo: try files(of: .video).count, .poseTrack: try files(of: .poseTrack).count]
    }

    // MARK: Copying out

    /// Copies every media file into `destination`, keeping the per-kind folders. Returns the number of files
    /// copied. Used by `DataExporter`; the copies are ordinary files with no special attributes.
    @discardableResult
    public func copyAll(to destination: URL) throws -> Int {
        let fileManager = FileManager.default
        var copied = 0
        for kind in MediaKind.allCases {
            let target = destination.appendingPathComponent(kind.directoryName, isDirectory: true)
            try fileManager.createDirectory(at: target, withIntermediateDirectories: true, attributes: nil)
            for file in try files(of: kind) {
                try fileManager.copyItem(at: try url(for: file), to: target.appendingPathComponent(file.name, isDirectory: false))
                copied += 1
            }
        }
        return copied
    }

    // MARK: File kinds

    /// True for a plain file. The item itself is examined: a symbolic link is a link, whatever it points at.
    private static func isRegularFile(_ url: URL) -> Bool {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        return (attributes?[.type] as? FileAttributeType) == .typeRegular
    }

    /// True when both URLs name the same file on disk (same volume, same file number), however the paths are
    /// spelled. False when either does not exist.
    private static func isSameFile(_ first: URL, _ second: URL) -> Bool {
        func identity(_ url: URL) -> [NSNumber]? {
            guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
                  let volume = attributes[.systemNumber] as? NSNumber,
                  let file = attributes[.systemFileNumber] as? NSNumber else { return nil }
            return [volume, file]
        }
        guard let firstIdentity = identity(first), let secondIdentity = identity(second) else { return false }
        return firstIdentity == secondIdentity
    }

    // MARK: Folders and iOS file attributes

    /// Creates the folder of a kind on first use. On iOS the root is flagged as excluded from backups and the
    /// folder gets the configured protection class. A failure here is thrown: no media is stored where the
    /// privacy defaults could not be applied.
    private func prepareDirectory(for kind: MediaKind) throws -> URL {
        let directory = directory(for: kind)
        if preparedKinds.contains(kind), FileManager.default.fileExists(atPath: directory.path) { return directory }
        let attributes = FileSecurity.directoryAttributes(for: configuration.protection)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: attributes)
        try FileSecurity.protect(itemAt: directory, with: configuration.protection)
        if configuration.excludesFromBackup {
            try FileSecurity.excludeFromBackup(root)
        }
        preparedKinds.insert(kind)
        return directory
    }

    /// A file that was moved or copied in keeps the protection class it was created with, so set it again.
    /// Best effort: the file is already inside a protected, backup-excluded folder, and failing here would
    /// lose track of a clip that has just been moved in.
    private func applyProtection(to url: URL) {
        do {
            try FileSecurity.protect(itemAt: url, with: configuration.protection)
        } catch {
            log.error("Could not set the protection class of a media file: \(error.localizedDescription)")
        }
    }
}
