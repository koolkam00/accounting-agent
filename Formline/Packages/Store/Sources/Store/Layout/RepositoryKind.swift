import Core
import Foundation

/// The repositories of the Store package. Every `RecordKind` is held by exactly one of them, which fixes where
/// that kind of record lives on the device.
public enum RepositoryKind: String, Codable, Sendable, CaseIterable {
    case sessions
    case media
    case shoes
    case profile
    case drillProgress
    case healthCache
    case painJournal

    /// The single repository that holds a record kind. The switch is exhaustive on purpose: adding a `RecordKind`
    /// to Core does not compile until someone decides where it is stored.
    public static func holder(of kind: RecordKind) -> RepositoryKind {
        switch kind {
        case .session: .sessions
        case .sessionVideo, .poseTrack: .media
        case .shoe: .shoes
        case .runnerProfile, .preferences: .profile
        case .drillProgress: .drillProgress
        case .driftReport, .watchMetricCache, .workoutShoeTag: .healthCache
        case .painEntry, .painPattern: .painJournal
        }
    }

    /// Record kinds this repository holds, in `RecordKind.allCases` order.
    public var recordKinds: [RecordKind] {
        RecordKind.allCases.filter { RepositoryKind.holder(of: $0) == self }
    }

    /// Where this repository keeps its records.
    public var location: StorageLocation {
        switch self {
        case .sessions, .shoes, .profile, .drillProgress: .mainStore
        case .healthCache: .healthStore
        case .painJournal: .painStore
        case .media: .mediaFiles
        }
    }

    /// The post-MVP flag the repository belongs to, if any. Writes are refused while it is off.
    public var featureFlag: FeatureFlag? {
        self == .painJournal ? .painJournal : nil
    }
}
