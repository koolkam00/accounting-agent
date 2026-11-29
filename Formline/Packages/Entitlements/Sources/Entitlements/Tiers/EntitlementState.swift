import Foundation

/// What the runner is entitled to right now, as last reported by an `EntitlementProviding`.
///
/// The initialiser keeps the value consistent, so a contradictory state ("free but in a trial") cannot exist:
/// - a `.free` state has no product, no expiry and no trial;
/// - `trialEndsAt` is only set during a trial, and defaults to `expiresAt` (a trial ends when its period does).
///
/// `tier` is the authority. `expiresAt` is informational (for "renews on …" copy): the App Store keeps an
/// entitlement alive through a billing grace period, when `expiresAt` is already in the past.
public struct EntitlementState: Sendable, Equatable, Hashable {
    /// Free or Pro. This alone decides what is unlocked.
    public let tier: Tier
    /// The subscription product behind a `.pro` tier.
    public let productID: String?
    /// End of the current paid (or trial) period.
    public let expiresAt: Date?
    /// True while the runner is in a free trial and has not been charged yet.
    public let isInTrial: Bool
    /// When the free trial ends and the first charge is due.
    public let trialEndsAt: Date?

    /// A consistent state: everything but `tier` is dropped for `.free`, and `trialEndsAt` is kept only during
    /// a trial (defaulting to `expiresAt`).
    public init(tier: Tier, productID: String? = nil, expiresAt: Date? = nil, isInTrial: Bool = false, trialEndsAt: Date? = nil) {
        self.tier = tier
        switch tier {
        case .free:
            self.productID = nil
            self.expiresAt = nil
            self.isInTrial = false
            self.trialEndsAt = nil
        case .pro:
            self.productID = productID
            self.expiresAt = expiresAt
            self.isInTrial = isInTrial
            self.trialEndsAt = isInTrial ? (trialEndsAt ?? expiresAt) : nil
        }
    }

    /// No subscription: the free core only.
    public static let free = EntitlementState(tier: .free)

    /// A paid Pro period.
    public static func pro(productID: String, expiresAt: Date?) -> EntitlementState {
        EntitlementState(tier: .pro, productID: productID, expiresAt: expiresAt)
    }

    /// A Pro free trial that ends (and first charges) at `trialEndsAt`.
    public static func proTrial(productID: String, trialEndsAt: Date?) -> EntitlementState {
        EntitlementState(tier: .pro, productID: productID, expiresAt: trialEndsAt, isInTrial: true, trialEndsAt: trialEndsAt)
    }

    /// True on the Pro tier, trial included.
    public var isPro: Bool { tier == .pro }
}
