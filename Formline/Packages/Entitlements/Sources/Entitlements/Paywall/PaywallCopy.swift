import Foundation

/// Every fixed string the paywall and the purchase flow can show. English only until the `localization` flag
/// ships. Linted in tests with `CopySafety` and `PaywallCopyRules` (see `allStaticCopy`).
public enum PaywallCopy {
    public static let title = "Formline Pro"
    /// Shown on the paywall above the list of what stays free.
    public static let freePromise = "Filming, analysis, every camera metric and your full history stay free."
    public static let freeListTitle = "Always free"
    public static let proListTitle = "What Pro adds"
    /// The Settings row that opens the paywall.
    public static let seeProRowTitle = "See Pro"

    public static let subscribeButtonTitle = "Subscribe"
    public static let startTrialButtonTitle = "Start free trial"
    public static let restoreButtonTitle = "Restore purchases"
    public static let closeButtonTitle = "Not now"

    /// How to cancel (Guideline 3.1.2).
    public static let howToCancel = "Cancel any time in Settings › Apple Account › Subscriptions, at least 24 hours before renewal."

    public static let purchasePending = "Your purchase is waiting for approval. Pro unlocks as soon as it is approved."
    public static let restored = "Formline Pro is restored."
    public static let nothingToRestore = "No Formline Pro subscription was found for this Apple Account."
    public static let offersUnavailable = "Plans can't be shown right now. Everything you already use keeps working."

    /// "€39.99 per year". Empty when the store gave no price.
    public static func priceAndPeriod(displayPrice: String, period: SubscriptionPeriod) -> String {
        let price = displayPrice.trimmingCharacters(in: .whitespacesAndNewlines)
        return price.isEmpty ? "" : "\(price) \(period.perPeriodPhrase)"
    }

    /// The trial terms, with the calendar date the trial ends.
    public static func trialTerms(duration: StorePeriod, endDateText: String, priceAndPeriod: String) -> String {
        "Free for \(duration.displayText). If you start today, the free trial ends on \(endDateText). "
            + "You then pay \(priceAndPeriod) unless you cancel at least 24 hours before the trial ends."
    }

    /// The automatic-renewal statement.
    public static func automaticRenewal(displayPrice: String, period: SubscriptionPeriod) -> String {
        let price = displayPrice.trimmingCharacters(in: .whitespacesAndNewlines)
        let amount = price.isEmpty ? "" : " at \(price)"
        return "The subscription renews automatically \(period.renewalPhrase)\(amount) until you cancel."
    }

    /// What to tell the runner when a purchase or restore throws.
    public static func message(for error: EntitlementError) -> String {
        switch error {
        case .productUnavailable:
            "This plan isn't available right now."
        case .verificationFailed:
            "The App Store could not confirm this purchase, so Pro was not unlocked. Try Restore purchases."
        case .storeUnavailable:
            "The App Store can't be reached right now. Try again later."
        }
    }

    /// Every fixed string above, for copy lint tests.
    public static var allStaticCopy: [String] {
        [
            title, freePromise, freeListTitle, proListTitle, seeProRowTitle,
            subscribeButtonTitle, startTrialButtonTitle, restoreButtonTitle, closeButtonTitle,
            howToCancel, purchasePending, restored, nothingToRestore, offersUnavailable,
            message(for: .productUnavailable(productID: "")), message(for: .verificationFailed), message(for: .storeUnavailable),
        ]
    }
}
