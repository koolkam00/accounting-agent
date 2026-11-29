import Core

/// Flat, stable JSON form: the event's `name` plus one key per payload value, e.g.
/// `{"name":"capture_started","view":"side","environment":"treadmill"}`.
/// Payload values are the raw values of their enums, or a JSON boolean.
extension AnalyticsEvent: Codable {
    enum CodingKeys: String, CodingKey {
        case name
        case view
        case environment
        case durationBucket
        case reason
        case detailed
        case metric
        case comparable
        case trigger
    }

    /// Reads the flat form. Throws for a name that is not an event of this version, and for a payload value
    /// outside its closed set. Keys the named event does not own are ignored.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(Kind.self, forKey: .name) {
        case .appOpened: self = .appOpened
        case .onboardingCompleted: self = .onboardingCompleted
        case .captureStarted:
            self = .captureStarted(view: try container.decode(CameraView.self, forKey: .view),
                                   environment: try container.decode(CaptureEnvironment.self, forKey: .environment))
        case .captureGateBlocked: self = .captureGateBlocked
        case .captureCompleted: self = .captureCompleted
        case .captureAbandoned: self = .captureAbandoned
        case .analysisCompleted:
            self = .analysisCompleted(durationBucket: try container.decode(AnalysisDurationBucket.self, forKey: .durationBucket))
        case .analysisRefused: self = .analysisRefused(try container.decode(RefusalReason.self, forKey: .reason))
        case .resultViewed: self = .resultViewed(detailed: try container.decode(Bool.self, forKey: .detailed))
        case .metricDetailOpened: self = .metricDetailOpened(try container.decode(MetricID.self, forKey: .metric))
        case .compareViewed: self = .compareViewed(comparable: try container.decode(Bool.self, forKey: .comparable))
        case .driftViewed: self = .driftViewed
        case .drillOpened: self = .drillOpened
        case .shareCardCreated: self = .shareCardCreated
        case .paywallShown: self = .paywallShown(trigger: try container.decode(AnalyticsPaywallTrigger.self, forKey: .trigger))
        case .purchaseCompleted: self = .purchaseCompleted
        case .exportRequested: self = .exportRequested
        case .deleteAllCompleted: self = .deleteAllCompleted
        }
    }

    /// Writes the flat form: `name`, then one key per payload value of this case and nothing else.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(kind, forKey: .name)
        // Every case is listed so that a new case cannot be added without deciding what it writes.
        switch self {
        case .appOpened, .onboardingCompleted, .captureGateBlocked, .captureCompleted, .captureAbandoned,
             .driftViewed, .drillOpened, .shareCardCreated, .purchaseCompleted, .exportRequested, .deleteAllCompleted:
            break
        case let .captureStarted(view, environment):
            try container.encode(view, forKey: .view)
            try container.encode(environment, forKey: .environment)
        case let .analysisCompleted(durationBucket):
            try container.encode(durationBucket, forKey: .durationBucket)
        case let .analysisRefused(reason):
            try container.encode(reason, forKey: .reason)
        case let .resultViewed(detailed):
            try container.encode(detailed, forKey: .detailed)
        case let .metricDetailOpened(metric):
            try container.encode(metric, forKey: .metric)
        case let .compareViewed(comparable):
            try container.encode(comparable, forKey: .comparable)
        case let .paywallShown(trigger):
            try container.encode(trigger, forKey: .trigger)
        }
    }
}
