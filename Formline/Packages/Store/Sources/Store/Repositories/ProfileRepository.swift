import Core
import Foundation

/// What the runner told Formline about themselves and how they like results shown
/// (`RecordKind.runnerProfile`, `RecordKind.preferences`). Main store.
public protocol ProfileRepository: RecordHolding {
    /// The saved profile, or an empty `RunnerProfile()` when nothing was saved yet.
    func runnerProfile() async throws -> RunnerProfile
    func saveRunnerProfile(_ profile: RunnerProfile) async throws

    /// The saved preferences, or the defaults.
    func displayPreferences() async throws -> DisplayPreferences
    func saveDisplayPreferences(_ preferences: DisplayPreferences) async throws

    /// The saved introduction progress, or `.notStarted`.
    func onboardingState() async throws -> OnboardingState
    func saveOnboardingState(_ state: OnboardingState) async throws

    /// False until `markFirstResultSeen()` is called. The paywall rule depends on it: the paywall never appears
    /// before the first result.
    func hasSeenFirstResult() async throws -> Bool
    /// One-way: once the runner has seen a result this stays true until all data is erased.
    func markFirstResultSeen() async throws
}

extension ProfileRepository {
    public static var repositoryKind: RepositoryKind { .profile }

    /// `hasSeenFirstResult()` for the paywall rule: when the stored value cannot be read the answer is `false`,
    /// so a storage problem can only ever keep the paywall hidden.
    public func hasSeenFirstResultFailingClosed() async -> Bool {
        (try? await hasSeenFirstResult()) ?? false
    }
}
