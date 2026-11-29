import Foundation

/// How a purchase attempt ended when nothing went wrong.
public enum PurchaseOutcome: String, Sendable, CaseIterable, Hashable {
    /// The store confirmed the purchase and the entitlement state now reflects it.
    case purchased
    /// Waiting for something outside the app (Ask to Buy approval, a bank check). Nothing is unlocked yet; if it
    /// completes, the new state arrives through `EntitlementProviding.updates`.
    case pending
    /// The runner closed the purchase sheet. Nothing was bought.
    case cancelled
}

/// What can go wrong when talking to the store.
public enum EntitlementError: Error, Sendable, Equatable, Hashable {
    /// The product is not one the paywall may sell, or the store does not list it.
    case productUnavailable(productID: String)
    /// The store returned a transaction it could not verify. Nothing was unlocked.
    case verificationFailed
    /// This customer may not buy anything (purchases are restricted on the device or the account).
    case purchasesNotAllowed
    /// The store could not be reached or reported a system problem.
    case storeUnavailable
}

/// The app's only door to purchases and to "is this runner Pro?".
///
/// Two implementations: `StaticEntitlementProvider` (scripted; simulator, UI tests, previews) and, on iOS,
/// `StoreKitEntitlementProvider`. Views never talk to StoreKit directly.
///
/// The paywall itself is not this protocol's business: whether it may appear is `PaywallPolicy`, what it must
/// say is `PaywallDisclosure`.
public protocol EntitlementProviding: Sendable {
    /// The entitlement state right now, re-read from the source of truth. Call it at launch and whenever the app
    /// returns to the foreground: a subscription that simply runs out produces no event.
    func currentState() async -> EntitlementState

    /// Every access returns a NEW stream. It yields the latest known state at once (when there is one), then
    /// each change, and finishes when the provider goes away. Any number of streams may be open. A stream stops
    /// being served when its consuming task is cancelled or when the stream itself is dropped.
    var updates: AsyncStream<EntitlementState> { get }

    /// The plans the paywall may show to this runner, monthly first. Never contains a weekly plan.
    func offers() async throws -> [SubscriptionOffer]

    /// Starts a purchase the runner asked for. Call it only from a paywall that `PaywallPolicy` allowed and whose
    /// `PaywallDisclosure.isComplete` is true.
    func purchase(productID: String) async throws -> PurchaseOutcome

    /// "Restore purchases": asks the store again and returns the state afterwards.
    @discardableResult
    func restore() async throws -> EntitlementState
}
