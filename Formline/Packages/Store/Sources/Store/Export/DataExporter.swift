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

    public init(repositories: RepositorySet, media: MediaStore, clock: any DateProviding) {
        self.repositories = repositories
        self.media = media
        self.clock = clock
    }

    /// Creates `Formline-Export-<UTC date>-<UTC time>` inside `parentDirectory` and fills it.
    /// When anything fails, the partly written folder is removed again and the error is rethrown.
    public func export(into parentDirectory: URL, options: ExportOptions = ExportOptions()) async throws -> URL {
        let exportedAt = clock.now()
        let folder = try Self.makeExportFolder(in: parentDirectory, at: exportedAt)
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

        try Self.write(try await repositories.sessions.allSessions(), to: .sessions, in: folder, using: encoder)
        try Self.write(try await repositories.shoes.allShoes(), to: .shoes, in: folder, using: encoder)
        try Self.write(try await repositories.profile.runnerProfile(), to: .profile, in: folder, using: encoder)
        let preferences = ExportedPreferences(display: try await repositories.profile.displayPreferences(),
                                              onboarding: try await repositories.profile.onboardingState(),
                                              hasSeenFirstResult: try await repositories.profile.hasSeenFirstResult())
        try Self.write(preferences, to: .preferences, in: folder, using: encoder)
        try Self.write(try await repositories.drillProgress.allCompletions(), to: .drillProgress, in: folder, using: encoder)
        let healthCache = ExportedHealthCache(driftReports: try await repositories.healthCache.driftReports(),
                                              workoutShoeTags: try await repositories.healthCache.workoutShoeTags(),
                                              watchMetricSeries: try await repositories.healthCache.allWatchMetricSeries())
        try Self.write(healthCache, to: .healthCache, in: folder, using: encoder)
        let painJournal = ExportedPainJournal(entries: try await repositories.painJournal.entries(),
                                              patterns: try await repositories.painJournal.patterns())
        try Self.write(painJournal, to: .painJournal, in: folder, using: encoder)

        let mediaFolder = folder.appendingPathComponent(ExportFile.mediaDirectoryName, isDirectory: true)
        try FileManager.default.createDirectory(at: mediaFolder, withIntermediateDirectories: true, attributes: nil)
        let copiedMedia = options.includeMedia ? try await media.copyAll(to: mediaFolder) : 0

        // The manifest says what is IN the export: when media was left out, its record kinds count zero.
        var included = try await StoreInventory.take(repositories: repositories, media: media).recordCounts
        if !options.includeMedia {
            for kind in MediaStore.recordKinds { included[kind] = 0 }
        }
        let counts = Dictionary(uniqueKeysWithValues: included.map { ($0.key.rawValue, $0.value) })
        let manifest = ExportManifest(formatVersion: ExportFile.formatVersion, exportedAt: exportedAt,
                                      includesMedia: options.includeMedia, recordCounts: counts, mediaFileCount: copiedMedia)
        try Self.write(manifest, to: .manifest, in: folder, using: encoder)
        try Data(ExportReadme.text(for: manifest).utf8)
            .write(to: folder.appendingPathComponent(ExportFile.readme.fileName, isDirectory: false), options: .atomic)
    }

    private static func write<Value: Encodable>(_ value: Value, to file: ExportFile, in folder: URL, using encoder: JSONEncoder) throws {
        try encoder.encode(value).write(to: folder.appendingPathComponent(file.fileName, isDirectory: false), options: .atomic)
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
