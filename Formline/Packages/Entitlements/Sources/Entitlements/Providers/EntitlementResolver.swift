import Foundation

/// A store transaction exactly as the store reports it: what a store adapter reads off the platform object.
public struct StoreTransactionDescription: Sendable, Equatable {
    /// The product the transaction is for.
    public var productID: String
    /// True only when the store's signature check passed.
    public var isVerified: Bool
    /// When the subscription period this transaction paid for ends.
    public var expiresAt: Date?
    /// Set when the store refunded or revoked the purchase.
    public var revokedAt: Date?
    /// True when a higher plan in the same group has replaced this transaction.
    public var isUpgraded: Bool
    /// True when the transaction is an introductory free trial (nothing charged yet).
    public var isFreeTrial: Bool

    /// Copies the store's values; nothing is checked here.
    public init(productID: String, isVerified: Bool, expiresAt: Date? = nil, revokedAt: Date? = nil,
                isUpgraded: Bool = false, isFreeTrial: Bool = false) {
        self.productID = productID
        self.isVerified = isVerified
        self.expiresAt = expiresAt
        self.revokedAt = revokedAt
        self.isUpgraded = isUpgraded
        self.isFreeTrial = isFreeTrial
    }
}

/// Turns the store's list of current entitlement transactions into an `EntitlementState`. Pure, so the rules
/// are unit-tested without StoreKit; the adapter makes no decision of its own.
public enum EntitlementResolver {
    /// A transaction grants Pro only when ALL of these hold:
    /// - the store verified it (**an unverified transaction never grants Pro**);
    /// - it has not been refunded or revoked;
    /// - it has not been replaced by an upgrade;
    /// - it is for one of the two Formline Pro products.
    ///
    /// Expiry is deliberately not compared with the clock: the caller passes the store's CURRENT entitlements,
    /// and the store keeps one current through a billing grace period, when its expiry date has already passed.
    public static func grantsPro(_ transaction: StoreTransactionDescription) -> Bool {
        transaction.isVerified
            && transaction.revokedAt == nil
            && !transaction.isUpgraded
            && ProProduct(productID: transaction.productID) != nil
    }

    /// `.free` when nothing grants Pro; otherwise Pro from the granting transaction that expires last.
    ///
    /// The result never depends on the order of the input: transactions that expire at the same moment are
    /// ranked by product identifier, and then a paid period ranks above a free trial (if the store ever lists
    /// both for one period, the runner has been charged and is not told they are still in a trial).
    public static func state(from transactions: [StoreTransactionDescription]) -> EntitlementState {
        let granting = transactions.filter(grantsPro)
        let best = granting.max { lhs, rhs in
            let left = lhs.expiresAt ?? .distantPast
            let right = rhs.expiresAt ?? .distantPast
            if left != right { return left < right }
            if lhs.productID != rhs.productID { return lhs.productID > rhs.productID }
            return lhs.isFreeTrial && !rhs.isFreeTrial
        }
        guard let best else { return .free }
        return EntitlementState(
            tier: .pro,
            productID: best.productID,
            expiresAt: best.expiresAt,
            isInTrial: best.isFreeTrial,
            trialEndsAt: best.isFreeTrial ? best.expiresAt : nil
        )
    }
}
