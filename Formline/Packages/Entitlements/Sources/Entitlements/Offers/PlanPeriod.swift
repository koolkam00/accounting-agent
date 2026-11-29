import Foundation

/// How often a plan the paywall may show is billed. There are exactly two: monthly and annual.
///
/// A weekly plan cannot be represented: there is no case for it, and `init(_:)` returns `nil` for a weekly (or any
/// other) store period, so `SubscriptionOffer` can never carry one (spec §1, Guideline 3.1.2: no weekly plans).
///
/// The name is deliberately not `SubscriptionPeriod`: StoreKit declares a top-level
/// `typealias SubscriptionPeriod = Product.SubscriptionPeriod` (iOS 18.4 SDK and later), so a file that imports
/// both StoreKit and this package could not use that name without qualifying it.
public enum PlanPeriod: String, Codable, Sendable, CaseIterable, Hashable {
    /// Billed once a month.
    case monthly
    /// Billed once a year.
    case annual

    /// `nil` for everything that is not billed once a month or once a year — every day-based period (weekly
    /// included) and multi-month plans other than twelve months.
    public init?(_ period: StorePeriod) {
        switch (period.unit, period.count) {
        case (.month, 1): self = .monthly
        case (.year, 1), (.month, 12): self = .annual
        default: return nil
        }
    }

    /// The time between renewals: one month or one year.
    public var storePeriod: StorePeriod {
        switch self {
        case .monthly: .oneMonth
        case .annual: .oneYear
        }
    }

    /// "per month" / "per year", as in "€39.99 per year".
    public var perPeriodPhrase: String {
        switch self {
        case .monthly: "per month"
        case .annual: "per year"
        }
    }

    /// "every month" / "every year", as in "renews automatically every year".
    public var renewalPhrase: String {
        switch self {
        case .monthly: "every month"
        case .annual: "every year"
        }
    }
}
