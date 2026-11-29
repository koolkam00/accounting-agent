import Foundation

/// One plan the paywall may show. Because `period` is a `PlanPeriod`, an offer is always monthly or
/// annual; a weekly plan cannot be built.
///
/// Offers that come from the App Store go through `OfferCatalog`, which also checks the product identifier, the
/// price and the introductory terms. Feed an offer to `PaywallDisclosure.make` to get the lines the paywall shows.
public struct SubscriptionOffer: Sendable, Hashable, Identifiable {
    /// The App Store product identifier to pass to `EntitlementProviding.purchase(productID:)`.
    public let productID: String
    /// The plan's name, e.g. "Formline Pro Annual".
    public let displayName: String
    /// The price as the store formats it for the runner's storefront, e.g. "€39.99". Never reformatted here.
    public let displayPrice: String
    /// How often the plan is billed: monthly or annual, never weekly.
    public let period: PlanPeriod
    /// Present only when this runner would actually get a free trial.
    public let trial: TrialTerms?

    /// An offer exactly as given. Offers built from store products should come from `OfferCatalog` instead,
    /// which also checks the product identifier, the price and the introductory terms.
    public init(productID: String, displayName: String, displayPrice: String, period: PlanPeriod, trial: TrialTerms? = nil) {
        self.productID = productID
        self.displayName = displayName
        self.displayPrice = displayPrice
        self.period = period
        self.trial = trial
    }

    /// The product identifier.
    public var id: String { productID }

    /// This offer with its trial removed (a runner who has already used the trial).
    public func withoutTrial() -> SubscriptionOffer {
        SubscriptionOffer(productID: productID, displayName: displayName, displayPrice: displayPrice, period: period, trial: nil)
    }
}

extension SubscriptionOffer {
    /// The monthly plan for the simulator, UI tests and previews. The price is a placeholder that mirrors
    /// `Resources/Formline.storekit`; real prices always come from the App Store.
    public static let simulatedMonthly = SubscriptionOffer(
        productID: ProProduct.monthly.productID,
        displayName: ProProduct.monthly.defaultDisplayName,
        displayPrice: "€5.99",
        period: .monthly
    )

    /// The annual plan with its 7-day free trial, for the simulator, UI tests and previews.
    public static let simulatedAnnual = SubscriptionOffer(
        productID: ProProduct.annual.productID,
        displayName: ProProduct.annual.defaultDisplayName,
        displayPrice: "€39.99",
        period: .annual,
        trial: .sevenDays
    )

    /// Both simulated plans, in the order the paywall lists them.
    public static let simulatedCatalog: [SubscriptionOffer] = [simulatedMonthly, simulatedAnnual]
}
