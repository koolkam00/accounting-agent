import Foundation

/// A step of the first-run introduction. Open-ended so the app can add steps without a Store change.
public struct OnboardingStep: RawRepresentable, Codable, Sendable, Hashable, Comparable {
    /// Stable name of the step; this is what is stored.
    public var rawValue: String

    /// Names a step. Use the constants below for the steps Formline ships with.
    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    /// The opening screen.
    public static let welcome = OnboardingStep(rawValue: "welcome")
    /// Height (needed for scale) and optional leg length.
    public static let profile = OnboardingStep(rawValue: "profile")
    /// How to film a clip.
    public static let filmingGuide = OnboardingStep(rawValue: "filmingGuide")
    /// The optional read-only Health access explanation.
    public static let healthAccess = OnboardingStep(rawValue: "healthAccess")

    /// Alphabetical by name. Only used to keep stored step lists in one stable order; it is not the order
    /// the steps are shown in.
    public static func < (lhs: OnboardingStep, rhs: OnboardingStep) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// How far the runner got through the introduction. Stored with the preferences.
public struct OnboardingState: Codable, Sendable, Equatable {
    /// True once the runner finished (or skipped to the end of) the introduction.
    public var isComplete: Bool
    /// When that happened; `nil` while `isComplete` is false.
    public var completedAt: Date?
    /// Sorted and free of duplicates.
    public private(set) var completedSteps: [OnboardingStep]

    /// Creates a state. `completedSteps` is sorted and de-duplicated.
    public init(isComplete: Bool = false, completedAt: Date? = nil, completedSteps: [OnboardingStep] = []) {
        self.isComplete = isComplete
        self.completedAt = completedAt
        self.completedSteps = Array(Set(completedSteps)).sorted()
    }

    /// Nothing done yet: what a new install starts with.
    public static let notStarted = OnboardingState()

    /// True when the runner has been through `step`.
    public func hasCompleted(_ step: OnboardingStep) -> Bool {
        completedSteps.contains(step)
    }

    /// Records that the runner has been through `step`. Safe to repeat.
    public mutating func markCompleted(_ step: OnboardingStep) {
        guard !completedSteps.contains(step) else { return }
        completedSteps.append(step)
        completedSteps.sort()
    }

    /// Marks the whole introduction as finished at `date`.
    public mutating func finish(at date: Date) {
        isComplete = true
        completedAt = date
    }
}
