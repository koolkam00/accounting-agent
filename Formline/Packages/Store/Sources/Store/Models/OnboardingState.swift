import Foundation

/// A step of the first-run introduction. Open-ended so the app can add steps without a Store change.
public struct OnboardingStep: RawRepresentable, Codable, Sendable, Hashable, Comparable {
    public var rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public static let welcome = OnboardingStep(rawValue: "welcome")
    /// Height (needed for scale) and optional leg length.
    public static let profile = OnboardingStep(rawValue: "profile")
    public static let filmingGuide = OnboardingStep(rawValue: "filmingGuide")
    /// The optional read-only Health access explanation.
    public static let healthAccess = OnboardingStep(rawValue: "healthAccess")

    public static func < (lhs: OnboardingStep, rhs: OnboardingStep) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// How far the runner got through the introduction. Stored with the preferences.
public struct OnboardingState: Codable, Sendable, Equatable {
    public var isComplete: Bool
    public var completedAt: Date?
    /// Sorted and free of duplicates.
    public private(set) var completedSteps: [OnboardingStep]

    public init(isComplete: Bool = false, completedAt: Date? = nil, completedSteps: [OnboardingStep] = []) {
        self.isComplete = isComplete
        self.completedAt = completedAt
        self.completedSteps = Array(Set(completedSteps)).sorted()
    }

    public static let notStarted = OnboardingState()

    public func hasCompleted(_ step: OnboardingStep) -> Bool {
        completedSteps.contains(step)
    }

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
