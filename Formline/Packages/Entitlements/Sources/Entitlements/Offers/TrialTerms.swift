import Foundation

/// A free trial attached to an offer: nothing is charged until it ends.
public struct TrialTerms: Sendable, Hashable {
    /// How long the trial lasts.
    public let duration: StorePeriod

    /// A free trial that lasts `duration`.
    public init(duration: StorePeriod) {
        self.duration = duration
    }

    /// The 7-day trial on the annual plan.
    public static let sevenDays = TrialTerms(duration: .sevenDays)

    /// When a trial started at `start` ends and the first charge is due, counted the way the App Store counts it
    /// (see `StorePeriod.date(after:calendar:)`): a 7-day trial ends exactly 168 hours after it starts, so one
    /// started at noon on 28 December ends at noon on 4 January of the next year.
    /// - Parameter calendar: only its time zone is read, and only for month- and year-long trials.
    public func endDate(startingAt start: Date, calendar: Calendar) -> Date? {
        duration.date(after: start, calendar: calendar)
    }
}
