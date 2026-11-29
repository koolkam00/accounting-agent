import Core
import Foundation

/// `ProfileRepository` that keeps everything in memory.
public actor InMemoryProfileRepository: ProfileRepository {
    private var profile: RunnerProfile?
    private var preferences: DisplayPreferences?
    private var onboarding: OnboardingState?
    private var firstResultSeen: Bool

    /// Starts with the given records; `nil` means "nothing saved yet", which reads back as the default.
    public init(profile: RunnerProfile? = nil, preferences: DisplayPreferences? = nil,
                onboarding: OnboardingState? = nil, hasSeenFirstResult: Bool = false) {
        self.profile = profile
        self.preferences = preferences
        self.onboarding = onboarding
        firstResultSeen = hasSeenFirstResult
    }

    public func runnerProfile() -> RunnerProfile {
        profile ?? RunnerProfile()
    }

    public func saveRunnerProfile(_ profile: RunnerProfile) {
        self.profile = profile
    }

    public func displayPreferences() -> DisplayPreferences {
        preferences ?? DisplayPreferences()
    }

    public func saveDisplayPreferences(_ preferences: DisplayPreferences) {
        self.preferences = preferences
    }

    public func onboardingState() -> OnboardingState {
        onboarding ?? .notStarted
    }

    public func saveOnboardingState(_ state: OnboardingState) {
        onboarding = state
    }

    public func hasSeenFirstResult() -> Bool {
        firstResultSeen
    }

    public func markFirstResultSeen() {
        firstResultSeen = true
    }

    public func recordCounts() -> [RecordKind: Int] {
        let preferenceRecords = [preferences != nil, onboarding != nil, firstResultSeen].filter { $0 }.count
        return [.runnerProfile: profile == nil ? 0 : 1, .preferences: preferenceRecords]
    }

    public func deleteAll() {
        profile = nil
        preferences = nil
        onboarding = nil
        firstResultSeen = false
    }
}
