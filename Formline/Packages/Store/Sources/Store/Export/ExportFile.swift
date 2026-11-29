import Foundation

/// The files of an export folder. `README.txt` explains each of them to the person reading the export.
public enum ExportFile: String, Sendable, CaseIterable {
    case sessions = "sessions.json"
    case shoes = "shoes.json"
    case profile = "profile.json"
    case preferences = "preferences.json"
    case drillProgress = "drill-progress.json"
    case healthCache = "health-cache.json"
    case painJournal = "pain-journal.json"
    case manifest = "manifest.json"
    case readme = "README.txt"

    /// Name of the file inside the export folder.
    public var fileName: String { rawValue }

    /// Folder inside the export that holds the media, with one sub-folder per `MediaKind`.
    public static let mediaDirectoryName = "Media"
    /// Version of the export layout, written to the manifest and the README.
    public static let formatVersion = 1

    /// Plain-language description used in the README.
    public var explanation: String {
        switch self {
        case .sessions:
            "One entry per filmed session: when and how it was filmed, every measurement with its confidence, the Focus, your note, and the names of its media files."
        case .shoes:
            "The shoes you added."
        case .profile:
            "Your height, leg length and display name, if you entered them."
        case .preferences:
            "Units, angle display and results layout, how far you got through the introduction, and whether you have seen a first result."
        case .drillProgress:
            "Each time you marked a drill as done."
        case .healthCache:
            "What Formline worked out from the running workouts it read from Apple Health: Form Drift reports, the Watch readings they were built from, and the shoe you tagged on each workout. Formline only reads from Health and never writes to it."
        case .painJournal:
            "Your pain journal entries and any patterns saved from them. \(ExportReadme.painNote)"
        case .manifest:
            "The export date, the format version and how many records of each kind are included."
        case .readme:
            "This file."
        }
    }
}
