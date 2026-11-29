import Foundation

/// Where a piece of stored data came from. Drives what may ever leave the device (App Store Guideline 5.1.3(ii)).
public enum DataOrigin: String, Codable, Sendable, CaseIterable {
    /// Derived from the camera: sessions, videos, pose tracks.
    case camera
    /// Read or derived from HealthKit / Apple Watch: workouts, Watch metrics, Form Drift results.
    case healthKit
    /// The pain journal.
    case painJournal
    /// Things the runner typed in or chose: profile, shoes, settings, drill progress.
    case userEntered
}

/// Every kind of record Formline persists. The sync mapping (Sync package) must cover every case.
public enum RecordKind: String, Codable, Sendable, CaseIterable {
    case session
    case sessionVideo
    case poseTrack
    case shoe
    case runnerProfile
    case preferences
    case drillProgress
    case workoutShoeTag
    case driftReport
    case watchMetricCache
    case painEntry
    case painPattern

    public var origin: DataOrigin {
        switch self {
        case .session, .sessionVideo, .poseTrack: .camera
        case .driftReport, .watchMetricCache, .workoutShoeTag: .healthKit
        case .painEntry, .painPattern: .painJournal
        case .shoe, .runnerProfile, .preferences, .drillProgress: .userEntered
        }
    }

    /// Personal health information may never be stored in iCloud.
    public var isPersonalHealthInformation: Bool {
        origin == .healthKit || origin == .painJournal
    }
}
