import Core

/// One way a metric can sit outside its band. It is what a drill targets and what a cue speaks to.
public struct FocusTarget: Codable, Sendable, Hashable {
    public var metric: MetricID
    public var direction: FocusDirection

    public init(metric: MetricID, direction: FocusDirection) {
        self.metric = metric
        self.direction = direction
    }

    public init(_ item: FocusItem) {
        self.init(metric: item.metric, direction: item.direction)
    }
}

/// Which (metric, direction) pairs can ever become a Focus (contract C1). Coaching content must cover all of them.
public enum FocusCatalog {
    /// Directions in which `metric` can become a Focus. Empty for metrics that never can
    /// (S9 foot strike, S11 speed and step length, observation metrics, Watch metrics).
    /// `elbowRange` is the one observation metric that may, and only when the range is small.
    public static func eligibleDirections(for metric: MetricID) -> [FocusDirection] {
        if metric.isExcludedFromFocus { return [] }
        if metric == .elbowRange { return [.belowBand] }
        return [.aboveBand, .belowBand]
    }

    public static func isEligible(_ target: FocusTarget) -> Bool {
        eligibleDirections(for: target.metric).contains(target.direction)
    }

    /// Every Focus-eligible pair, with every feature flag on, in catalog order.
    public static let allTargets: [FocusTarget] = MetricID.allCases.flatMap { metric in
        eligibleDirections(for: metric).map { FocusTarget(metric: metric, direction: $0) }
    }

    /// Pairs reachable with these flags: v1.1 metrics only appear when their flag is on.
    public static func eligibleTargets(flags: FeatureFlags) -> [FocusTarget] {
        allTargets.filter { flags.allows($0.metric) }
    }

    /// The MVP side-view pairs (S1–S8 and their second quantities).
    public static let mvpSideTargets: [FocusTarget] = allTargets.filter {
        $0.metric.source == .sideCamera && $0.metric.release == .mvp
    }
}
