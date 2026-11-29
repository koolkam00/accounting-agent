import Core

/// Everything Formline may ever note about how the app is used.
///
/// The vocabulary is closed and coarse on purpose. A case carries nothing, or only values from small closed
/// sets: Core enums, the bucketed enums of this package, or a `Bool`. It never carries free text, a number
/// measured from the runner, a metric value, a date, or an identifier of a person, session, shoe or workout.
/// Because every payload is a closed set, the full list of possible events is finite: see `allCases`.
///
/// Events are handed to an `AnalyticsSink`. No sink sends them anywhere.
public enum AnalyticsEvent: Sendable, Equatable, Hashable {
    /// The app was launched. Once per launch, not on every return to the foreground.
    case appOpened
    /// The runner finished onboarding.
    case onboardingCompleted
    /// Guided capture was opened for this view and environment.
    case captureStarted(view: CameraView, environment: CaptureEnvironment)
    /// A live check kept the runner from recording.
    case captureGateBlocked
    /// A clip was recorded and accepted for analysis.
    case captureCompleted
    /// The runner left capture without a clip.
    case captureAbandoned
    /// An analysis produced a result. The bucket is the time the device spent, never anything about the run.
    case analysisCompleted(durationBucket: AnalysisDurationBucket)
    /// The app declined to report on a clip. A refusal with several reasons is recorded once per reason.
    case analysisRefused(RefusalReason)
    /// A result screen was shown, in Simple or Detailed form.
    case resultViewed(detailed: Bool)
    /// The detail screen of one metric was opened. Which metric, never its value.
    case metricDetailOpened(MetricID)
    /// Two sessions were shown side by side; `comparable` is whether verdicts could be given.
    case compareViewed(comparable: Bool)
    /// A Form Drift report was shown.
    case driftViewed
    /// A drill was opened.
    case drillOpened
    /// A share card image was made.
    case shareCardCreated
    /// The paywall was shown.
    case paywallShown(trigger: AnalyticsPaywallTrigger)
    /// A purchase went through.
    case purchaseCompleted
    /// The runner asked for an export of their data.
    case exportRequested
    /// "Delete everything" finished.
    ///
    /// With a `LocalAnalyticsSink`, note this before calling its `clear()`, or not at all: noted afterwards it
    /// starts a new log file, and "delete everything" would leave that file behind.
    case deleteAllCompleted
}

extension AnalyticsEvent {
    /// One event per reason of a refusal, in the refusal's order. An `AnalysisRefusal` can hold several reasons
    /// and an event carries exactly one.
    public static func refusals(for refusal: AnalysisRefusal) -> [AnalyticsEvent] {
        refusal.reasons.map { .analysisRefused($0) }
    }
}
