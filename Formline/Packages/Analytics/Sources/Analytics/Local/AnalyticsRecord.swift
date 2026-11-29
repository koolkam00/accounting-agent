import Foundation

/// One event as `LocalAnalyticsSink` keeps it: the event and when it was noted.
///
/// JSON form (one line of the local log): the event's flat form plus `at`, an ISO 8601 date-time in UTC, e.g.
/// `{"at":"2026-11-29T14:02:11Z","environment":"treadmill","name":"capture_started","view":"side"}`.
public struct AnalyticsRecord: Sendable, Equatable, Hashable, Codable {
    /// What happened.
    public let event: AnalyticsEvent
    /// When the event was noted, cut to the whole second.
    public let recordedAt: Date

    /// `recordedAt` is cut to the whole second; a date that is not a number becomes 1970-01-01T00:00:00Z.
    public init(event: AnalyticsEvent, recordedAt: Date) {
        self.event = event
        self.recordedAt = Self.wholeSecond(recordedAt)
    }

    /// Cuts a date to the whole second and keeps it inside the range every platform can write as a date-time.
    private static func wholeSecond(_ date: Date) -> Date {
        let seconds = date.timeIntervalSince1970
        guard seconds.isFinite else { return Date(timeIntervalSince1970: 0) }
        let lowest = Date.distantPast.timeIntervalSince1970
        let highest = Date.distantFuture.timeIntervalSince1970
        return Date(timeIntervalSince1970: min(highest, max(lowest, seconds.rounded(.down))))
    }

    private enum CodingKeys: String, CodingKey {
        case at
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let text = try container.decode(String.self, forKey: .at)
        guard let date = try? Date.ISO8601FormatStyle().parse(text) else {
            throw DecodingError.dataCorruptedError(forKey: .at, in: container, debugDescription: "Not an ISO 8601 date-time")
        }
        self.init(event: try AnalyticsEvent(from: decoder), recordedAt: date)
    }

    public func encode(to encoder: any Encoder) throws {
        try event.encode(to: encoder)
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(Date.ISO8601FormatStyle().format(recordedAt), forKey: .at)
    }
}
