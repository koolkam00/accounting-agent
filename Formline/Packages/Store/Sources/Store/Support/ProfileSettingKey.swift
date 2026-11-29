import Core
import Foundation

/// Keys of the single-value records `ProfileRepository` keeps in the main store.
enum ProfileSettingKey: String, CaseIterable, Sendable {
    case runnerProfile
    case displayPreferences
    case onboardingState
    case firstResultSeen

    var recordKind: RecordKind {
        self == .runnerProfile ? .runnerProfile : .preferences
    }
}

/// Stored form of the "has seen a first result" latch.
struct FirstResultLatch: Codable, Equatable, Sendable {
    var hasSeenFirstResult: Bool
}
