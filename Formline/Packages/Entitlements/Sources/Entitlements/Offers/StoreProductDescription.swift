import Foundation

/// An introductory offer exactly as the store reports it. No decisions are made here.
public struct StoreIntroductoryOffer: Sendable, Equatable {
    public enum PaymentMode: String, Sendable, CaseIterable {
        /// Nothing is charged for the offer period.
        case freeTrial
        /// A reduced price for each of several periods.
        case payAsYouGo
        /// A reduced price paid once for the offer period.
        case payUpFront
        /// A mode this app version does not know.
        case unknown
    }

    public var paymentMode: PaymentMode
    /// Length of one offer period; `nil` when the store reported a unit this app version does not know.
    public var period: StorePeriod?
    /// How many periods the offer lasts.
    public var periodCount: Int

    public init(paymentMode: PaymentMode, period: StorePeriod?, periodCount: Int = 1) {
        self.paymentMode = paymentMode
        self.period = period
        self.periodCount = periodCount
    }
}

/// A store product exactly as the store reports it: what a store adapter reads off the platform object before
/// any rule is applied. `OfferCatalog` turns it into a `SubscriptionOffer`, or refuses.
public struct StoreProductDescription: Sendable, Equatable {
    public var productID: String
    public var displayName: String
    /// Localised price string from the store.
    public var displayPrice: String
    /// Time between renewals; `nil` when the product is not a subscription or reports an unknown unit.
    public var billingPeriod: StorePeriod?
    public var introductoryOffer: StoreIntroductoryOffer?
    /// Whether THIS customer would get the introductory offer (they have not used one in the group before).
    public var isEligibleForIntroductoryOffer: Bool

    public init(productID: String, displayName: String, displayPrice: String, billingPeriod: StorePeriod?,
                introductoryOffer: StoreIntroductoryOffer? = nil, isEligibleForIntroductoryOffer: Bool = false) {
        self.productID = productID
        self.displayName = displayName
        self.displayPrice = displayPrice
        self.billingPeriod = billingPeriod
        self.introductoryOffer = introductoryOffer
        self.isEligibleForIntroductoryOffer = isEligibleForIntroductoryOffer
    }
}
