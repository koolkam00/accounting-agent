import Core
import Foundation

/// The media folder: videos, pose-track sidecars (JSON) and thumbnails as plain files under one injected root.
/// Sessions refer to their media by file name only; this store owns the folder layout.
///
/// Holds `RecordKind.sessionVideo` and `RecordKind.poseTrack`. Pure `FileManager`. On iOS the folders and files
/// additionally get a data-protection class and the root is kept out of device backups (`MediaStoreConfiguration`).
public actor MediaStore: RecordHolding {
    public static var repositoryKind: RepositoryKind { .media }

    public nonisolated let root: URL
    public nonisolated let configuration: MediaStoreConfiguration
    private var preparedKinds: Set<MediaKind> = []
    private let log = Log(category: "MediaStore")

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

    public nonisolated func url(for file: MediaFile) throws -> URL {
        try url(for: file.name, kind: file.kind)
    }

    public nonisolated func directory(for kind: MediaKind) -> URL {
        root.appendingPathComponent(kind.directoryName, isDirectory: true)
    }

    public nonisolated func exists(_ file: MediaFile) -> Bool {
        guard let url = try? url(for: file) else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }

    // MARK: Adding

    /// Moves or copies a file into the store and returns its new name, `<session id>.<extension>`.
    /// A file already stored for the same session and kind under that name is replaced.
    @discardableResult
    public func importFile(at source: URL, as kind: MediaKind, sessionID: UUID, mode: MediaImportMode = .move) throws -> String {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: source.path) else {
            throw StoreError.fileNotFound(source.lastPathComponent)
        }
        let name = MediaFileNaming.fileName(sessionID: sessionID, kind: kind, sourceName: source.lastPathComponent)
        let destination = try prepareDirectory(for: kind).appendingPathComponent(name, isDirectory: false)
        if source.standardizedFileURL.path == destination.standardizedFileURL.path { return name }
        if fileManager.fileExists(atPath: destination.path) {
            try fileManager.removeItem(at: destination)
        }
        switch mode {
        case .move: try fileManager.moveItem(at: source, to: destination)
        case .copy: try fileManager.copyItem(at: source, to: destination)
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

    public func data(for file: MediaFile) throws -> Data {
        let url = try url(for: file)
        guard FileManager.default.fileExists(atPath: url.path) else { throw StoreError.fileNotFound(file.name) }
        return try Data(contentsOf: url)
    }

    public func loadPoseTrack(named name: String) throws -> PoseTrack {
        try JSONDecoder().decode(PoseTrack.self, from: try data(for: MediaFile(kind: .poseTrack, name: name)))
    }

    // MARK: Listing

    /// Files of one kind, ordered by name. Hidden files are ignored.
    public func files(of kind: MediaKind) throws -> [MediaFile] {
        let directory = directory(for: kind)
        guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(atPath: directory.path)
            .filter(MediaFileNaming.isValid)
            .sorted()
            .map { MediaFile(kind: kind, name: $0) }
    }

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
