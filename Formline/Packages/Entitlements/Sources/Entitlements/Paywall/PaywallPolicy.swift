import Foundation

/// Things that happen WITHOUT the runner asking for the paywall. They exist as values so that code which would
/// like to show a paywall on its own initiative has to say so, and is refused: there are no automatic
/// interstitials in Formline.
public enum AutomaticPaywallTrigger: String, Sendable, CaseIterable, Hashable {
    /// The app was launched.
    case appLaunch
    /// The app came back to the foreground.
    case appBecameActive
    /// Onboarding was completed.
    case onboardingFinished
    /// A result appeared on screen.
    case resultShown
    /// A session was saved.
    case sessionSaved
    /// The history list was opened.
    case historyOpened
    /// Some amount of time passed.
    case timer
}

/// What made the app consider showing the paywall.
public enum PaywallTrigger: Sendable, Hashable {
    /// The runner tapped a feature that needs Pro.
    case proFeatureTapped(AppFeature)
    /// The runner tapped "See Pro" in Settings.
    case seeProTappedInSettings
    /// Anything the runner did not ask for. Always refused.
    case automatic(AutomaticPaywallTrigger)

    /// True only for the two things a runner does on purpose to see Pro.
    public var isUserInitiated: Bool {
        switch self {
        case .proFeatureTapped, .seeProTappedInSettings: true
        case .automatic: false
        }
    }
}

/// Everything `PaywallPolicy` needs to know. Build it from live app state at the moment of the tap.
public struct PaywallContext: Sendable, Equatable {
    /// The runner has seen at least one finished result (the stored first-result latch). When that latch cannot
    /// be read, pass `false`.
    public var hasSeenFirstResult: Bool
    /// The capture flow is open in any state: setup, calibrating, armed, recording or reviewing.
    public var isCaptureInProgress: Bool
    /// A clip is being analysed, in the foreground or in the background.
    public var isAnalysisInProgress: Bool
    /// What made the app consider the paywall.
    public var trigger: PaywallTrigger

    /// A context from live app state. There are no default values: every caller states all four facts.
    public init(hasSeenFirstResult: Bool, isCaptureInProgress: Bool, isAnalysisInProgress: Bool, trigger: PaywallTrigger) {
        self.hasSeenFirstResult = hasSeenFirstResult
        self.isCaptureInProgress = isCaptureInProgress
        self.isAnalysisInProgress = isAnalysisInProgress
        self.trigger = trigger
    }
}

/// One reason the paywall must stay hidden.
public enum PaywallRefusal: String, Sendable, CaseIterable, Hashable {
    /// The runner has not seen a first result yet.
    case beforeFirstResult
    /// The capture flow is open.
    case captureInProgress
    /// A clip is being analysed.
    case analysisInProgress
    /// The runner did not ask for it.
    case notUserInitiated
    /// The tapped feature is free, so there is nothing to sell.
    case featureIsFree
}

/// The answer from `PaywallPolicy.decide(_:)`.
public enum PaywallDecision: Sendable, Equatable {
    /// The paywall may be shown now.
    case present
    /// The paywall must not be shown; every reason that applies, in `PaywallRefusal.allCases` order.
    case doNotPresent([PaywallRefusal])

    /// True only for `.present`. Use this, not `refusals.isEmpty`, to decide whether to show the paywall.
    public var isPresentable: Bool { self == .present }

    /// Why the paywall must stay hidden; empty for `.present`.
    public var refusals: [PaywallRefusal] {
        switch self {
        case .present: []
        case .doNotPresent(let refusals): refusals
        }
    }
}

/// When the paywall may appear (spec §1, Guideline 3.1.2: "The paywall never appears before the first result or
/// during capture").
public enum PaywallPolicy {
    /// The paywall may be presented ONLY when ALL of these hold:
    /// - the runner has seen their first result;
    /// - no capture is in progress;
    /// - no analysis is in progress;
    /// - the trigger is user-initiated: a tap on a Pro feature, or "See Pro" in Settings.
    ///
    /// A tap on a free feature never leads to the paywall. Every other trigger is automatic and is refused.
    /// Callers must route EVERY paywall presentation through this function and dismiss a paywall that is already
    /// on screen as soon as a decision for the current state would be `doNotPresent`.
    public static func decide(_ context: PaywallContext) -> PaywallDecision {
        var refusals: [PaywallRefusal] = []
        if !context.hasSeenFirstResult { refusals.append(.beforeFirstResult) }
        if context.isCaptureInProgress { refusals.append(.captureInProgress) }
        if context.isAnalysisInProgress { refusals.append(.analysisInProgress) }
        if !context.trigger.isUserInitiated { refusals.append(.notUserInitiated) }
        if case .proFeatureTapped(let feature) = context.trigger, feature.requiredTier == .free {
            refusals.append(.featureIsFree)
        }
        return refusals.isEmpty ? .present : .doNotPresent(refusals)
    }
}
