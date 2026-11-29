import Foundation

/// A length of time the way the App Store states one: a whole number of days, months or years.
///
/// Weeks are stored as days (one week = 7 days). StoreKit testing reports a one-week period as "1 week" and the
/// production App Store reports the same period as "7 days"; both become the same value here.
///
/// This type can describe ANY period, including weekly ones. It is used for trial lengths and for what the store
/// reports. What the paywall may sell is the narrower `SubscriptionPeriod`.
public struct StorePeriod: Sendable, Hashable {
    public enum Unit: String, Sendable, CaseIterable, Hashable {
        case day
        case month
        case year
    }

    public let unit: Unit
    /// Always at least 1.
    public let count: Int

    /// `nil` unless `count` is at least 1.
    public init?(unit: Unit, count: Int) {
        guard count >= 1 else { return nil }
        self.unit = unit
        self.count = count
    }

    private init(checkedUnit unit: Unit, count: Int) {
        self.unit = unit
        self.count = count
    }

    public static let sevenDays = StorePeriod(checkedUnit: .day, count: 7)
    public static let oneMonth = StorePeriod(checkedUnit: .month, count: 1)
    public static let oneYear = StorePeriod(checkedUnit: .year, count: 1)

    public static func days(_ count: Int) -> StorePeriod? { StorePeriod(unit: .day, count: count) }

    /// Stored as `7 × count` days.
    public static func weeks(_ count: Int) -> StorePeriod? {
        let (days, overflow) = count.multipliedReportingOverflow(by: 7)
        return overflow ? nil : StorePeriod(unit: .day, count: days)
    }

    public static func months(_ count: Int) -> StorePeriod? { StorePeriod(unit: .month, count: count) }
    public static func years(_ count: Int) -> StorePeriod? { StorePeriod(unit: .year, count: count) }

    /// Parses the simple ISO 8601 durations a StoreKit configuration file uses: `P3D`, `P1W`, `P1M`, `P1Y`.
    /// Anything else (combined designators, time parts, signs, a zero count) is `nil`.
    public init?(iso8601 text: String) {
        guard text.hasPrefix("P"), let designator = text.last else { return nil }
        let digits = text.dropFirst().dropLast()
        guard !digits.isEmpty, digits.allSatisfy({ ("0"..."9").contains($0) }), let count = Int(digits) else { return nil }
        let parsed: StorePeriod?
        switch designator {
        case "D": parsed = .days(count)
        case "W": parsed = .weeks(count)
        case "M": parsed = .months(count)
        case "Y": parsed = .years(count)
        default: parsed = nil
        }
        guard let parsed else { return nil }
        self = parsed
    }

    /// This period repeated `factor` times (`7 days × 2 = 14 days`). `nil` unless `factor` is at least 1.
    public func multiplied(by factor: Int) -> StorePeriod? {
        guard factor >= 1 else { return nil }
        let (total, overflow) = count.multipliedReportingOverflow(by: factor)
        return overflow ? nil : StorePeriod(unit: unit, count: total)
    }

    /// The moment this long after `start`, counted on `calendar`: 7 days after 28 December is 4 January, one month
    /// after 31 January is the last day of February. The time of day is kept (in the calendar's time zone).
    public func date(after start: Date, calendar: Calendar) -> Date? {
        var components = DateComponents()
        switch unit {
        case .day: components.day = count
        case .month: components.month = count
        case .year: components.year = count
        }
        return calendar.date(byAdding: components, to: start)
    }

    /// Exactly one week.
    public var isWeekly: Bool { unit == .day && count == 7 }

    /// English text for copy: "7 days", "1 month", "1 year".
    public var displayText: String {
        let word: String
        switch unit {
        case .day: word = count == 1 ? "day" : "days"
        case .month: word = count == 1 ? "month" : "months"
        case .year: word = count == 1 ? "year" : "years"
        }
        return "\(count) \(word)"
    }
}
