import Core
import Foundation

/// A scripted `EntitlementProviding` with no store behind it: the provider for the simulator, UI tests and
/// previews (`RuntimeMode.simulated`). Purchases succeed at once unless the script says otherwise.
///
/// Behaviour that mirrors the App Store, so screens can be exercised honestly:
/// - buying a plan with a trial starts the trial once; afterwards `offers()` no longer advertises one;
/// - a `.pending` purchase unlocks nothing until `resolvePendingPurchase(approved:)`;
/// - `restore()` finds only what the script says the store holds.
public actor StaticEntitlementProvider: EntitlementProviding {
    /// What the next call to `purchase(productID:)` does.
    public enum PurchaseStep: Sendable, Equatable {
        /// The purchase goes through: `.purchased`, and the state becomes Pro (a trial when the plan has one).
        case succeed
        /// Ask to Buy: `.pending`, nothing unlocked until `resolvePendingPurchase(approved:)`.
        case pending
        /// The runner closes the purchase sheet: `.cancelled`, nothing changes.
        case cancel
        /// The purchase throws this error; nothing changes.
        case fail(EntitlementError)
    }

    /// What the pretend store does. Change it later with `enqueue(_:)`, `setRestoredState(_:)` and
    /// `setStoreError(_:)`.
    public struct Script: Sendable, Equatable {
        /// Consumed one per purchase, in order. When it runs out every purchase succeeds.
        public var purchases: [PurchaseStep]
        /// What "Restore purchases" finds at the store; `nil` means nothing beyond the current state.
        public var restoredState: EntitlementState?
        /// When set, `offers()` and `restore()` throw it (a store that cannot be reached).
        public var storeError: EntitlementError?

        /// By default every purchase succeeds, restore finds nothing new and the store is reachable.
        public init(purchases: [PurchaseStep] = [], restoredState: EntitlementState? = nil, storeError: EntitlementError? = nil) {
            self.purchases = purchases
            self.restoredState = restoredState
            self.storeError = storeError
        }
    }

    private let catalog: [SubscriptionOffer]
    private let clock: any DateProviding
    private let calendar: Calendar
    private let broadcaster: EntitlementBroadcaster
    private var state: EntitlementState
    private var script: Script
    private var hasUsedTrial: Bool
    private var pendingProductID: String?
    /// Product identifiers passed to `purchase(productID:)`, oldest first.
    public private(set) var purchaseAttempts: [String] = []
    /// How many times `restore()` was called.
    public private(set) var restoreCount = 0

    /// - Parameters:
    ///   - state: the starting state (`.free` by default).
    ///   - offers: what `offers()` returns (`SubscriptionOffer.simulatedCatalog` by default).
    ///   - script: what purchases and restores do (see `Script`).
    ///   - clock: supplies "now" for trial and renewal dates.
    ///   - calendar: its time zone is used when a month- or year-long period is added, as in
    ///     `StorePeriod.date(after:calendar:)`.
    public init(
        state: EntitlementState = .free,
        offers: [SubscriptionOffer] = SubscriptionOffer.simulatedCatalog,
        script: Script = Script(),
        clock: any DateProviding = SystemDateProvider(),
        calendar: Calendar = .current
    ) {
        self.state = state
        self.catalog = offers
        self.script = script
        self.clock = clock
        self.calendar = calendar
        self.hasUsedTrial = state.isInTrial
        self.broadcaster = EntitlementBroadcaster(initial: state)
    }

    deinit {
        broadcaster.finish()
    }

    // MARK: EntitlementProviding

    /// The scripted state. It never expires by itself; use `setState(_:)`.
    public func currentState() -> EntitlementState { state }

    /// A new stream per access: the current state at once, then every change, until the provider goes away.
    public nonisolated var updates: AsyncStream<EntitlementState> { broadcaster.stream() }

    /// The catalogue given at creation, without trials once the trial has been used. Throws the scripted
    /// `storeError` when one is set.
    public func offers() throws -> [SubscriptionOffer] {
        if let error = script.storeError { throw error }
        return hasUsedTrial ? catalog.map { $0.withoutTrial() } : catalog
    }

    /// Runs the next scripted `PurchaseStep` (success when the script is empty). A product that is not in the
    /// catalogue throws `productUnavailable` and consumes no step.
    public func purchase(productID: String) throws -> PurchaseOutcome {
        purchaseAttempts.append(productID)
        guard let offer = catalog.first(where: { $0.productID == productID }) else {
            throw EntitlementError.productUnavailable(productID: productID)
        }
        let step = script.purchases.isEmpty ? PurchaseStep.succeed : script.purchases.removeFirst()
        switch step {
        case .succeed:
            grant(offer)
            return .purchased
        case .pending:
            pendingProductID = productID
            return .pending
        case .cancel:
            return .cancelled
        case .fail(let error):
            throw error
        }
    }

    /// Applies the scripted `restoredState`, if any, and returns the state afterwards. Throws the scripted
    /// `storeError` when one is set.
    @discardableResult
    public func restore() throws -> EntitlementState {
        restoreCount += 1
        if let error = script.storeError { throw error }
        if let restored = script.restoredState { set(restored) }
        return state
    }

    // MARK: Scripting

    /// Replaces the state, as the store would after an expiry, a refund or a purchase on another device.
    public func setState(_ newState: EntitlementState) {
        set(newState)
    }

    /// Appends a step to the purchase script.
    public func enqueue(_ step: PurchaseStep) {
        script.purchases.append(step)
    }

    /// Replaces what `restore()` finds.
    public func setRestoredState(_ restored: EntitlementState?) {
        script.restoredState = restored
    }

    /// Makes `offers()` and `restore()` fail (or work again with `nil`).
    public func setStoreError(_ error: EntitlementError?) {
        script.storeError = error
    }

    /// Finishes a `.pending` purchase the way Ask to Buy does: approved purchases unlock Pro and reach
    /// `updates`; declined ones change nothing. Does nothing when no purchase is pending.
    public func resolvePendingPurchase(approved: Bool) {
        guard let productID = pendingProductID else { return }
        pendingProductID = nil
        guard approved, let offer = catalog.first(where: { $0.productID == productID }) else { return }
        grant(offer)
    }

    // MARK: Internals

    private func grant(_ offer: SubscriptionOffer) {
        let now = clock.now()
        if let trial = offer.trial, !hasUsedTrial {
            hasUsedTrial = true
            set(.proTrial(productID: offer.productID, trialEndsAt: trial.endDate(startingAt: now, calendar: calendar)))
        } else {
            set(.pro(productID: offer.productID, expiresAt: offer.period.storePeriod.date(after: now, calendar: calendar)))
        }
    }

    private func set(_ newState: EntitlementState) {
        state = newState
        if newState.isInTrial { hasUsedTrial = true }
        broadcaster.publish(newState)
    }
}
