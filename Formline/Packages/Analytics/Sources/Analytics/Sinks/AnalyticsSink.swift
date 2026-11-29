/// Receives product events.
///
/// Rules for every implementation: `record` returns quickly, never throws, and nothing it is given ever leaves
/// the device. The app's default sink is `NoOpAnalyticsSink`.
public protocol AnalyticsSink: Sendable {
    /// Notes one event.
    func record(_ event: AnalyticsEvent)
}

extension AnalyticsSink {
    /// Notes several events in order, e.g. `AnalyticsEvent.refusals(for:)`.
    public func record(contentsOf events: some Sequence<AnalyticsEvent>) {
        for event in events {
            record(event)
        }
    }
}

extension AnalyticsSink where Self == NoOpAnalyticsSink {
    /// The default sink: discards everything.
    public static var noOp: NoOpAnalyticsSink { NoOpAnalyticsSink() }
}
