import Core
import Foundation

/// The four places Formline keeps data on the device: three separate SwiftData stores (each its own file and
/// `ModelContainer`) and the media folder. None of them is ever attached to CloudKit.
public enum StorageLocation: String, Codable, Sendable, CaseIterable {
    /// Camera-derived results and things the runner typed in.
    case mainStore
    /// HealthKit-derived cache. Device-only; re-derived per device.
    case healthStore
    /// Pain journal. Device-only.
    case painStore
    /// Videos, pose-track sidecars and thumbnails, as plain files.
    case mediaFiles

    /// The only data origins a location may ever hold. Keeps personal health information out of the main store.
    public var allowedOrigins: Set<DataOrigin> {
        switch self {
        case .mainStore: [.camera, .userEntered]
        case .healthStore: [.healthKit]
        case .painStore: [.painJournal]
        case .mediaFiles: [.camera]
        }
    }

    /// True for the two stores that exist to keep personal health information apart from everything else.
    public var holdsPersonalHealthInformation: Bool {
        allowedOrigins.contains(.healthKit) || allowedOrigins.contains(.painJournal)
    }

    /// Privacy default: videos and personal health information stay out of device backups (a backup may be
    /// stored in iCloud). Only the main store, with results and settings, is backed up.
    public var isExcludedFromBackup: Bool {
        self != .mainStore
    }

    /// Folder under the storage root.
    public var directoryName: String {
        switch self {
        case .mainStore: "Main"
        case .healthStore: "Health"
        case .painStore: "Pain"
        case .mediaFiles: "Media"
        }
    }

    /// The SwiftData store behind this location; `nil` for the media folder, which is plain files.
    public var database: StoreDatabase? {
        switch self {
        case .mainStore: .main
        case .healthStore: .health
        case .painStore: .pain
        case .mediaFiles: nil
        }
    }
}
