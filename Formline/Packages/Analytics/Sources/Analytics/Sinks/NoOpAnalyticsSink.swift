/// The default sink. Discards every event: nothing is kept in memory, nothing is written.
public struct NoOpAnalyticsSink: AnalyticsSink {
    /// Makes a sink that keeps nothing. Every instance behaves the same.
    public init() {}

    /// Does nothing with the event.
    public func record(_ event: AnalyticsEvent) {}
}
