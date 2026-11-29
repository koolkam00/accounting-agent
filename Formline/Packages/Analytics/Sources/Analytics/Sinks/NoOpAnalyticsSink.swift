/// The default sink. Discards every event: nothing is kept in memory, nothing is written.
public struct NoOpAnalyticsSink: AnalyticsSink {
    public init() {}

    public func record(_ event: AnalyticsEvent) {}
}
