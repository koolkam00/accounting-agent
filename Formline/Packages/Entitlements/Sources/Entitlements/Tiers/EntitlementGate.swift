import Core
import Foundation

/// What the app should do with a feature for this runner.
public enum FeatureAccess: String, Sendable, CaseIterable, Hashable {
    /// Open it.
    case available
    /// Show it as a Pro feature. A tap may lead to the paywall, but only if `PaywallPolicy` allows it.
    case requiresPro
    /// Its feature flag is off, so it does not exist in this build: hide it and never offer it for sale.
    case notReleased
}

/// The single place that answers "may this runner use this feature?".
public enum EntitlementGate {
    /// Rules, in order:
    /// 1. A free feature is always `.available`. Neither the tier nor any feature flag is consulted.
    /// 2. A Pro feature whose `requiredFlags` are not all on is `.notReleased`, even for a Pro subscriber.
    /// 3. Otherwise a Pro feature is `.available` on the Pro tier and `.requiresPro` on the free tier.
    public static func access(to feature: AppFeature, state: EntitlementState, flags: FeatureFlags) -> FeatureAccess {
        guard feature.requiredTier != .free else { return .available }
        guard feature.requiredFlags.allSatisfy(flags.isEnabled) else { return .notReleased }
        return state.tier.includes(feature.requiredTier) ? .available : .requiresPro
    }

    /// True when `access(to:state:flags:)` is `.available`.
    public static func isAvailable(_ feature: AppFeature, state: EntitlementState, flags: FeatureFlags) -> Bool {
        access(to: feature, state: state, flags: flags) == .available
    }

    /// Every feature this runner can use now, in catalogue order.
    public static func availableFeatures(state: EntitlementState, flags: FeatureFlags) -> [AppFeature] {
        AppFeature.allCases.filter { isAvailable($0, state: state, flags: flags) }
    }

    /// The Pro features the paywall may list: only the ones that exist in this build.
    public static func paywallFeatures(flags: FeatureFlags) -> [AppFeature] {
        AppFeature.proFeatures.filter { access(to: $0, state: .free, flags: flags) == .requiresPro }
    }
}
