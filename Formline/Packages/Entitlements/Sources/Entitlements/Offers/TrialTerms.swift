import Foundation

/// A free trial attached to an offer: nothing is charged until it ends.
public struct TrialTerms: Sendable, Hashable {
    /// How long the trial lasts.
    public let duration: StorePeriod

    public init(duration: StorePeriod) {
        self.duration = duration
    }

    /// The 7-day trial on the annual plan.
    public static let sevenDays = TrialTerms(duration: .sevenDays)

    /// When a trial started at `start` ends and the first charge is due, counted on `calendar`
    /// (so a trial started on 28 December ends on 4 January of the next year).
    public func endDate(startingAt start: Date, calendar: Calendar) -> Date? {
        duration.date(after: start, calendar: calendar)
    }
}
