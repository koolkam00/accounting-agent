import Core
import Foundation

/// Writes a copy of everything Formline stores into a local folder and returns the folder's URL.
/// Nothing is uploaded anywhere: what happens to the folder afterwards is up to the runner.
///
/// The folder holds one JSON file per area (`ExportFile`), a `Media` folder and a `README.txt` that explains each
/// file. Personal health information (the HealthKit-derived cache and the pain journal) is included because it is
/// the runner's own data; the README says so in plain words.
public struct DataExporter: Sendable {
    private let repositories: RepositorySet
    private let media: MediaStore
    private let clock: any DateProviding

    /// - Parameters:
    ///   - repositories: Every repository to read from. Nothing is changed in them.
    ///   - media: The media folder to copy from.
    ///   - clock: Names the export folder and stamps the manifest.
    public init(repositories: RepositorySet, media: MediaStore, clock: any DateProviding) {
        self.repositories = repositories
        self.media = media
        self.clock = clock
    }

    /// Creates `Formline-Export-<UTC date>-<UTC time>` inside `parentDirectory` and fills it.
    /// When anything fails, the partly written folder is removed again and the error is rethrown.
    ///
    /// Nothing outside the new folder is written, changed or removed (apart from creating `parentDirectory`
    /// when it does not exist). On iOS the new folder is flagged as excluded from device backups: it holds
    /// personal health information, and until the runner hands it on it stays as private as the stores it was
    /// copied from. Prefer a temporary folder, and delete the export once it has been shared.
    public func export(into parentDirectory: URL, options: ExportOptions = ExportOptions()) async throws -> URL {
        let exportedAt = clock.now()
        let folder = try Self.makeExportFolder(in: parentDirectory, at: exportedAt)
        Self.keepOutOfBackups(folder)
        do {
            try await fill(folder, exportedAt: exportedAt, options: options)
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
        return folder
    }

    /// `Formline-Export-20260301-073005`, from the injected clock.
    public static func folderName(at date: Date) -> String {
        let stamp = ExportTimestamp.string(from: date)
        let digits = stamp.prefix(19).filter { $0.isNumber }
        return "Formline-Export-\(digits.prefix(8))-\(digits.suffix(6))"
    }

    private func fill(_ folder: URL, exportedAt: Date, options: ExportOptions) async throws {
        let encoder = ExportCoding.makeEncoder()

        let sessions = try await repositories.sessions.allSessions()
        try Self.write(sessions, to: .sessions, in: folder, using: encoder)
        let shoes = try await repositories.shoes.allShoes()
        try Self.write(shoes, to: .shoes, in: folder, using: encoder)
        try Self.write(try await repositories.profile.runnerProfile(), to: .profile, in: folder, using: encoder)
        let preferences = ExportedPreferences(display: try await repositories.profile.displayPreferences(),
                                              onboarding: try await repositories.profile.onboardingState(),
                                              hasSeenFirstResult: try await repositories.profile.hasSeenFirstResult())
        try Self.write(preferences, to: .preferences, in: folder, using: encoder)
        let completions = try await repositories.drillProgress.allCompletions()
        try Self.write(completions, to: .drillProgress, in: folder, using: encoder)
        let healthCache = ExportedHealthCache(driftReports: try await repositories.healthCache.driftReports(),
                                              workoutShoeTags: try await repositories.healthCache.workoutShoeTags(),
                                              watchMetricSeries: try await repositories.healthCache.allWatchMetricSeries())
        try Self.write(healthCache, to: .healthCache, in: folder, using: encoder)
        let painJournal = ExportedPainJournal(entries: try await repositories.painJournal.entries(),
                                              patterns: try await repositories.painJournal.patterns())
        try Self.write(painJournal, to: .painJournal, in: folder, using: encoder)

        let mediaFolder = folder.appendingPathComponent(ExportFile.mediaDirectoryName, isDirectory: true)
        try FileManager.default.createDirectory(at: mediaFolder, withIntermediateDirectories: true, attributes: nil)
        var copiedMedia: [MediaKind: Int] = [:]
        if options.includeMedia {
            try await media.copyAll(to: mediaFolder)
            for kind in MediaKind.allCases {
                let copied = mediaFolder.appendingPathComponent(kind.directoryName, isDirectory: true)
                copiedMedia[kind] = try FileManager.default.contentsOfDirectory(atPath: copied.path).count
            }
        }

        let contents = Contents(sessions: sessions.count, shoes: shoes.count, completions: completions.count, healthCache: healthCache,
                                painJournal: painJournal, profileRecords: try await repositories.profile.recordCounts(),
                                copiedMedia: copiedMedia)
        let counts = Dictionary(uniqueKeysWithValues: RecordKind.allCases.map { ($0.rawValue, contents.count(of: $0)) })
        let manifest = ExportManifest(formatVersion: ExportFile.formatVersion, exportedAt: exportedAt, includesMedia: options.includeMedia,
                                      recordCounts: counts, mediaFileCount: copiedMedia.values.reduce(0, +))
        try Self.write(manifest, to: .manifest, in: folder, using: encoder)
        try Data(ExportReadme.text(for: manifest).utf8)
            .write(to: folder.appendingPathComponent(ExportFile.readme.fileName, isDirectory: false), options: .atomic)
    }

    /// What one export holds, so the manifest counts exactly what was written into the folder and nothing else:
    /// a stored record that could not be read is not in the export and is not counted, and media that was left
    /// out counts zero.
    private struct Contents {
        var sessions: Int
        var shoes: Int
        var completions: Int
        var healthCache: ExportedHealthCache
        var painJournal: ExportedPainJournal
        /// The profile repository's own counts: its files are always written, with defaults for anything not
        /// saved yet, so only the repository knows how many records stand behind them.
        var profileRecords: [RecordKind: Int]
        /// Files in the export's media folder, per kind. Empty when media was left out.
        var copiedMedia: [MediaKind: Int]

        /// Exhaustive on purpose: a new `RecordKind` in Core does not compile until the export accounts for it.
        func count(of kind: RecordKind) -> Int {
            switch kind {
            case .session: sessions
            case .sessionVideo: copiedMedia[.video] ?? 0
            case .poseTrack: copiedMedia[.poseTrack] ?? 0
            case .shoe: shoes
            case .runnerProfile, .preferences: profileRecords[kind] ?? 0
            case .drillProgress: completions
            case .workoutShoeTag: healthCache.workoutShoeTags.count
            case .driftReport: healthCache.driftReports.count
            case .watchMetricCache: healthCache.watchMetricSeries.count
            case .painEntry: painJournal.entries.count
            case .painPattern: painJournal.patterns.count
            }
        }
    }

    private static func write<Value: Encodable>(_ value: Value, to file: ExportFile, in folder: URL, using encoder: JSONEncoder) throws {
        try encoder.encode(value).write(to: folder.appendingPathComponent(file.fileName, isDirectory: false), options: .atomic)
    }

    /// Best effort (iOS only; a no-op elsewhere): the caller may have chosen a location where the flag cannot
    /// be set, and that must not make exporting impossible.
    private static func keepOutOfBackups(_ folder: URL) {
        do {
            try FileSecurity.excludeFromBackup(folder)
        } catch {
            Log(category: "DataExporter").error("Could not keep an export folder out of device backups: \(error.localizedDescription)")
        }
    }

    /// Creates a new, empty folder; a numeric suffix is added when the name is already taken.
    private static func makeExportFolder(in parentDirectory: URL, at date: Date) throws -> URL {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: parentDirectory, withIntermediateDirectories: true, attributes: nil)
        let baseName = folderName(at: date)
        var candidate = parentDirectory.appendingPathComponent(baseName, isDirectory: true)
        var suffix = 2
        while fileManager.fileExists(atPath: candidate.path) {
            candidate = parentDirectory.appendingPathComponent("\(baseName)-\(suffix)", isDirectory: true)
            suffix += 1
        }
        try fileManager.createDirectory(at: candidate, withIntermediateDirectories: false, attributes: nil)
        return candidate
    }
}
