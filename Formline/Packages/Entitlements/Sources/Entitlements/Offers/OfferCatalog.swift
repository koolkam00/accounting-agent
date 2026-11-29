import Foundation

/// Why a store product is not shown on the paywall.
public enum OfferRejection: String, Error, Sendable, CaseIterable, Hashable {
    /// Not one of the two Formline Pro products.
    case unknownProduct
    /// Not billed monthly or annually — a weekly plan, any other period, or not a subscription at all.
    case periodNotOffered
    /// A known product whose billing period is not the one that product must have.
    case periodDoesNotMatchProduct
    /// The store returned no price to show.
    case missingPrice
    /// The customer would get introductory terms the paywall cannot state exactly (a reduced introductory
    /// price, or a free trial of unknown length).
    case introductoryTermsNotDisclosable
}

/// Decides which store products become paywall offers. Pure: store adapters only translate platform objects
/// into `StoreProductDescription`s and hand them over.
public enum OfferCatalog {
    /// Turns one store product into an offer, or says why not. Rules, in order:
    /// 1. The product must be one of `ProProduct` (`unknownProduct`).
    /// 2. Its billing period must be monthly or annual; weekly and everything else is refused (`periodNotOffered`).
    /// 3. The period must be the one that product is defined with (`periodDoesNotMatchProduct`).
    /// 4. It must have a price string (`missingPrice`).
    /// 5. Introductory terms: no offer, or a customer who is not eligible → no trial. An eligible customer with
    ///    a free trial of known length → that trial. Anything else — a reduced introductory price, an unknown
    ///    mode or length — is refused (`introductoryTermsNotDisclosable`): Formline shows no discounts, and the
    ///    paywall never shows a price that is not the price charged.
    public static func offer(from product: StoreProductDescription) -> Result<SubscriptionOffer, OfferRejection> {
        guard let known = ProProduct(productID: product.productID) else { return .failure(.unknownProduct) }
        guard let billingPeriod = product.billingPeriod, let period = SubscriptionPeriod(billingPeriod) else {
            return .failure(.periodNotOffered)
        }
        guard period == known.period else { return .failure(.periodDoesNotMatchProduct) }
        let price = product.displayPrice.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !price.isEmpty else { return .failure(.missingPrice) }

        var trial: TrialTerms?
        if let introductory = product.introductoryOffer, product.isEligibleForIntroductoryOffer {
            guard introductory.paymentMode == .freeTrial,
                  let duration = introductory.period?.multiplied(by: introductory.periodCount)
            else { return .failure(.introductoryTermsNotDisclosable) }
            trial = TrialTerms(duration: duration)
        }

        let name = product.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        return .success(SubscriptionOffer(
            productID: known.productID,
            displayName: name.isEmpty ? known.defaultDisplayName : name,
            displayPrice: price,
            period: period,
            trial: trial
        ))
    }

    /// The offers the paywall shows: every product that passes `offer(from:)`, at most one per product, in
    /// catalogue order (monthly, then annual) whatever order the store returned them in.
    public static func paywallOffers(from products: [StoreProductDescription]) -> [SubscriptionOffer] {
        ProProduct.allCases.compactMap { known in
            products.lazy
                .filter { $0.productID == known.productID }
                .compactMap { try? offer(from: $0).get() }
                .first
        }
    }
}
