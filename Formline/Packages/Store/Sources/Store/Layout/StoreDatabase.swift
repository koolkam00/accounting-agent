import Foundation

/// The three SwiftData stores. Each has its own file, its own schema and its own `ModelContainer`, and none is
/// ever attached to CloudKit.
public enum StoreDatabase: String, Codable, Sendable, CaseIterable {
    /// Camera-derived results and things the runner typed in.
    case main
    /// HealthKit-derived cache. Device-only.
    case health
    /// Pain journal. Device-only.
    case pain

    /// The storage location (and so the folder) this store lives in.
    public var location: StorageLocation {
        switch self {
        case .main: .mainStore
        case .health: .healthStore
        case .pain: .painStore
        }
    }

    /// File name of the store inside its folder.
    public var storeFileName: String {
        switch self {
        case .main: "Formline.store"
        case .health: "FormlineHealth.store"
        case .pain: "FormlinePain.store"
        }
    }

    /// Name of the store's `ModelConfiguration`.
    public var configurationName: String {
        switch self {
        case .main: "FormlineMain"
        case .health: "FormlineHealth"
        case .pain: "FormlinePain"
        }
    }
}
