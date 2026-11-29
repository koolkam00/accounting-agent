extension AnalyticsEvent {
    /// Which event this is, without its payload. The raw value is the event's stable name.
    ///
    /// One case per case of `AnalyticsEvent`, with the same spelling and in the same order; what each one
    /// means is documented there. Names are part of the local log's file format: never rename one, add a new
    /// case instead.
    public enum Kind: String, Sendable, Codable, CaseIterable, Hashable {
        case appOpened = "app_opened"
        case onboardingCompleted = "onboarding_completed"
        case captureStarted = "capture_started"
        case captureGateBlocked = "capture_gate_blocked"
        case captureCompleted = "capture_completed"
        case captureAbandoned = "capture_abandoned"
        case analysisCompleted = "analysis_completed"
        case analysisRefused = "analysis_refused"
        case resultViewed = "result_viewed"
        case metricDetailOpened = "metric_detail_opened"
        case compareViewed = "compare_viewed"
        case driftViewed = "drift_viewed"
        case drillOpened = "drill_opened"
        case shareCardCreated = "share_card_created"
        case paywallShown = "paywall_shown"
        case purchaseCompleted = "purchase_completed"
        case exportRequested = "export_requested"
        case deleteAllCompleted = "delete_all_completed"
    }

    /// The event without its payload.
    public var kind: Kind {
        switch self {
        case .appOpened: .appOpened
        case .onboardingCompleted: .onboardingCompleted
        case .captureStarted: .captureStarted
        case .captureGateBlocked: .captureGateBlocked
        case .captureCompleted: .captureCompleted
        case .captureAbandoned: .captureAbandoned
        case .analysisCompleted: .analysisCompleted
        case .analysisRefused: .analysisRefused
        case .resultViewed: .resultViewed
        case .metricDetailOpened: .metricDetailOpened
        case .compareViewed: .compareViewed
        case .driftViewed: .driftViewed
        case .drillOpened: .drillOpened
        case .shareCardCreated: .shareCardCreated
        case .paywallShown: .paywallShown
        case .purchaseCompleted: .purchaseCompleted
        case .exportRequested: .exportRequested
        case .deleteAllCompleted: .deleteAllCompleted
        }
    }

    /// Stable name, e.g. `"capture_started"`. The same for every payload of one case.
    public var name: String { kind.rawValue }
}
