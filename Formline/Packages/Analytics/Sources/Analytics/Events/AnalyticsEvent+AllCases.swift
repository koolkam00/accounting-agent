import Core

extension AnalyticsEvent: CaseIterable {
    /// Every event that can exist, payloads included, in declaration order. The list is finite because every
    /// payload comes from a closed set, so it can be shown to the runner in full.
    public static var allCases: [AnalyticsEvent] {
        Kind.allCases.flatMap(events(of:))
    }

    /// Every event of one kind: one for a case without a payload, one per payload combination otherwise.
    public static func events(of kind: Kind) -> [AnalyticsEvent] {
        switch kind {
        case .appOpened: [.appOpened]
        case .onboardingCompleted: [.onboardingCompleted]
        case .captureStarted:
            CameraView.allCases.flatMap { view in
                CaptureEnvironment.allCases.map { AnalyticsEvent.captureStarted(view: view, environment: $0) }
            }
        case .captureGateBlocked: [.captureGateBlocked]
        case .captureCompleted: [.captureCompleted]
        case .captureAbandoned: [.captureAbandoned]
        case .analysisCompleted: AnalysisDurationBucket.allCases.map { .analysisCompleted(durationBucket: $0) }
        case .analysisRefused: RefusalReason.allCases.map { .analysisRefused($0) }
        case .resultViewed: [.resultViewed(detailed: false), .resultViewed(detailed: true)]
        case .metricDetailOpened: MetricID.allCases.map { .metricDetailOpened($0) }
        case .compareViewed: [.compareViewed(comparable: false), .compareViewed(comparable: true)]
        case .driftViewed: [.driftViewed]
        case .drillOpened: [.drillOpened]
        case .shareCardCreated: [.shareCardCreated]
        case .paywallShown: AnalyticsPaywallTrigger.allCases.map { .paywallShown(trigger: $0) }
        case .purchaseCompleted: [.purchaseCompleted]
        case .exportRequested: [.exportRequested]
        case .deleteAllCompleted: [.deleteAllCompleted]
        }
    }
}
