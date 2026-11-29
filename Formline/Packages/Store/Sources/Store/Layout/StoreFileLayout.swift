import Foundation

/// Where every store lives under one injected root directory:
///
///     <root>/Main/Formline.store            camera-derived + user-entered
///     <root>/Health/FormlineHealth.store    HealthKit-derived cache (device-only)
///     <root>/Pain/FormlinePain.store        pain journal (device-only)
///     <root>/Media/{Videos,PoseTracks,Thumbnails}/
///
/// Each store has its own folder so its SQLite side files stay with it and a whole folder can be kept out of backups.
public struct StoreFileLayout: Sendable, Equatable {
    /// The folder everything lives under. Give Formline a folder of its own: `removeEverything()` deletes it whole.
    public let root: URL

    /// - Parameter root: A folder used for nothing but Formline's stores and media.
    public init(root: URL) {
        self.root = root
    }

    /// The folder of one storage location, directly under `root`.
    public func directory(for location: StorageLocation) -> URL {
        root.appendingPathComponent(location.directoryName, isDirectory: true)
    }

    /// File URL of a SwiftData store.
    public func storeURL(for database: StoreDatabase) -> URL {
        directory(for: database.location).appendingPathComponent(database.storeFileName, isDirectory: false)
    }

    /// Root folder to hand to `MediaStore`.
    public var mediaRoot: URL { directory(for: .mediaFiles) }

    /// Creates the folders. On iOS, folders whose location `isExcludedFromBackup` are flagged so.
    /// Throws when a folder cannot be created or flagged: nothing is stored where the privacy default could not be applied.
    public func prepare() throws {
        for location in StorageLocation.allCases {
            let directory = directory(for: location)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: nil)
            if location.isExcludedFromBackup {
                try FileSecurity.excludeFromBackup(directory)
            }
        }
    }

    /// Deletes the root folder with every store and all media. Call only while no `ModelContainer` is open on it
    /// (for example at the next launch after an erase), because open SQLite files cannot be removed safely.
    public func removeEverything() throws {
        guard FileManager.default.fileExists(atPath: root.path) else { return }
        try FileManager.default.removeItem(at: root)
    }
}
