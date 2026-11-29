#if canImport(StoreKit) && os(iOS)
import Core
import Foundation
import StoreKit

/// The App Store behind `EntitlementProviding`, using StoreKit 2.
///
/// Deliberately thin: it reads `Product` and `Transaction` values, copies their fields into
/// `StoreProductDescription` / `StoreTransactionDescription`, and lets `OfferCatalog` and `EntitlementResolver`
/// (pure, unit-tested) make every decision. In particular an unverified transaction is passed on marked
/// `isVerified: false`, so it can never grant Pro, and it is never finished.
///
/// Create ONE instance at launch (the composition root) and keep it: the initialiser starts the
/// `Transaction.updates` listener, which must be running before any purchase can complete outside the app
/// (Ask to Buy, another device, a renewal).
///
/// This type opens no network connection of its own; all App Store traffic belongs to the system's StoreKit
/// service. `offers()`, `purchase(productID:)` and `restore()` are only reached from the paywall, which
/// `PaywallPolicy` keeps away from capture and analysis.
///
/// Purchases use `Product.purchase(options:)`, which finds the active scene itself on iOS. (Apple suggests the
/// SwiftUI `PurchaseAction` for SwiftUI apps; it is equivalent on iOS and would put StoreKit into the views.)
public actor StoreKitEntitlementProvider: EntitlementProviding {
    private static let log = Log(category: "entitlements")

    private let broadcaster: EntitlementBroadcaster
    private let listener: Task<Void, Never>
    private let initialLoad: Task<Void, Never>
    /// Store products that passed `OfferCatalog`, by product identifier. Only these can be bought.
    private var purchasable: [String: StoreKit.Product] = [:]

    public init() {
        let broadcaster = EntitlementBroadcaster()
        self.broadcaster = broadcaster
        // Neither task captures `self`: both work through the broadcaster, so the listener can start right here.
        listener = Task(priority: .background) {
            for await update in StoreKit.Transaction.updates {
                _ = await StoreKitEntitlementProvider.refresh(publishingTo: broadcaster)
                if case .verified(let transaction) = update {
                    await transaction.finish()
                } else {
                    StoreKitEntitlementProvider.log.error("Ignored an unverified transaction update")
                }
            }
        }
        initialLoad = Task {
            _ = await StoreKitEntitlementProvider.refresh(publishingTo: broadcaster)
        }
    }

    deinit {
        listener.cancel()
        initialLoad.cancel()
        broadcaster.finish()
    }

    // MARK: EntitlementProviding

    /// Re-reads `Transaction.currentEntitlements` every time, so an expired subscription is noticed even though
    /// expiry produces no transaction update.
    public func currentState() async -> EntitlementState {
        await Self.refresh(publishingTo: broadcaster)
    }

    public nonisolated var updates: AsyncStream<EntitlementState> { broadcaster.stream() }

    public func offers() async throws -> [SubscriptionOffer] {
        let products: [StoreKit.Product]
        do {
            products = try await StoreKit.Product.products(for: ProProduct.allProductIDs)
        } catch {
            throw EntitlementError.storeUnavailable
        }
        var descriptions: [StoreProductDescription] = []
        for product in products {
            let description = await Self.describe(product)
            descriptions.append(description)
        }
        let offers = OfferCatalog.paywallOffers(from: descriptions)
        var sellable: [String: StoreKit.Product] = [:]
        for product in products where offers.contains(where: { $0.productID == product.id }) {
            sellable[product.id] = product
        }
        purchasable = sellable
        return offers
    }

    public func purchase(productID: String) async throws -> PurchaseOutcome {
        if purchasable[productID] == nil {
            _ = try await offers()
        }
        guard let product = purchasable[productID] else {
            throw EntitlementError.productUnavailable(productID: productID)
        }

        let result: StoreKit.Product.PurchaseResult
        do {
            result = try await product.purchase()
        } catch StoreKitError.userCancelled {
            return .cancelled
        } catch {
            throw EntitlementError.storeUnavailable
        }

        switch result {
        case .success(let verification):
            guard case .verified(let transaction) = verification else {
                Self.log.error("A purchase returned an unverified transaction; nothing was unlocked")
                throw EntitlementError.verificationFailed
            }
            let purchased = Self.describe(transaction, isVerified: true)
            _ = await Self.refresh(publishingTo: broadcaster, including: purchased)
            await transaction.finish()
            return .purchased
        case .pending:
            return .pending
        case .userCancelled:
            return .cancelled
        @unknown default:
            return .cancelled
        }
    }

    /// `AppStore.sync()` may ask the runner to sign in, so call this only from the Restore purchases button.
    @discardableResult
    public func restore() async throws -> EntitlementState {
        do {
            try await AppStore.sync()
        } catch StoreKitError.userCancelled {
            // The runner closed the App Store sign-in sheet. Fall through and report what is already known.
        } catch {
            throw EntitlementError.storeUnavailable
        }
        return await Self.refresh(publishingTo: broadcaster)
    }

    // MARK: Reading entitlements

    /// Reads the store's current entitlements, resolves them and publishes the result. `extra` is a transaction
    /// the caller has just received from a purchase, in case the store's list does not include it yet.
    private static func refresh(publishingTo broadcaster: EntitlementBroadcaster,
                                including extra: StoreTransactionDescription? = nil) async -> EntitlementState {
        let ticket = broadcaster.makeTicket()
        var transactions: [StoreTransactionDescription] = []
        if let extra { transactions.append(extra) }
        for await result in StoreKit.Transaction.currentEntitlements {
            if case .verified(let transaction) = result {
                transactions.append(describe(transaction, isVerified: true))
            } else if case .unverified(let transaction, _) = result {
                transactions.append(describe(transaction, isVerified: false))
            }
        }
        let state = EntitlementResolver.state(from: transactions)
        broadcaster.publish(state, ticket: ticket)
        return state
    }

    // MARK: Translating platform values (no decisions below this line)

    private static func describe(_ transaction: StoreKit.Transaction, isVerified: Bool) -> StoreTransactionDescription {
        var isFreeTrial = false
        if let offer = transaction.offer {
            isFreeTrial = offer.type == StoreKit.Transaction.OfferType.introductory
                && offer.paymentMode == StoreKit.Transaction.Offer.PaymentMode.freeTrial
        }
        return StoreTransactionDescription(
            productID: transaction.productID,
            isVerified: isVerified,
            expiresAt: transaction.expirationDate,
            revokedAt: transaction.revocationDate,
            isUpgraded: transaction.isUpgraded,
            isFreeTrial: isFreeTrial
        )
    }

    private static func describe(_ product: StoreKit.Product) async -> StoreProductDescription {
        guard let subscription = product.subscription else {
            return StoreProductDescription(
                productID: product.id,
                displayName: product.displayName,
                displayPrice: product.displayPrice,
                billingPeriod: nil
            )
        }
        var introductory: StoreIntroductoryOffer?
        if let offer = subscription.introductoryOffer {
            introductory = StoreIntroductoryOffer(
                paymentMode: paymentMode(offer.paymentMode),
                period: period(offer.period),
                periodCount: offer.periodCount
            )
        }
        let isEligible = await subscription.isEligibleForIntroOffer
        return StoreProductDescription(
            productID: product.id,
            displayName: product.displayName,
            displayPrice: product.displayPrice,
            billingPeriod: period(subscription.subscriptionPeriod),
            introductoryOffer: introductory,
            isEligibleForIntroductoryOffer: isEligible
        )
    }

    /// `nil` for a unit this app version does not know, which `OfferCatalog` then refuses.
    private static func period(_ period: StoreKit.Product.SubscriptionPeriod) -> StorePeriod? {
        let unit = period.unit
        if unit == .day { return .days(period.value) }
        if unit == .week { return .weeks(period.value) }
        if unit == .month { return .months(period.value) }
        if unit == .year { return .years(period.value) }
        return nil
    }

    private static func paymentMode(_ mode: StoreKit.Product.SubscriptionOffer.PaymentMode) -> StoreIntroductoryOffer.PaymentMode {
        if mode == .freeTrial { return .freeTrial }
        if mode == .payAsYouGo { return .payAsYouGo }
        if mode == .payUpFront { return .payUpFront }
        return .unknown
    }
}
#endif
