import Foundation

/// The two Formline Pro subscription products. They sit in one subscription group, so a runner holds at most one.
/// The raw value is the App Store product identifier.
public enum ProProduct: String, Sendable, CaseIterable, Hashable {
    case monthly = "app.formline.pro.monthly"
    case annual = "app.formline.pro.annual"

    /// Name of the subscription group in App Store Connect and in `Resources/Formline.storekit`.
    public static let subscriptionGroupName = "Formline Pro"

    public var productID: String { rawValue }

    public init?(productID: String) {
        self.init(rawValue: productID)
    }

    /// The billing period this product must have. A store product that reports anything else is not offered.
    public var period: SubscriptionPeriod {
        switch self {
        case .monthly: .monthly
        case .annual: .annual
        }
    }

    /// Used when the store returns no display name.
    public var defaultDisplayName: String {
        switch self {
        case .monthly: "Formline Pro Monthly"
        case .annual: "Formline Pro Annual"
        }
    }

    /// `["app.formline.pro.monthly", "app.formline.pro.annual"]`
    public static var allProductIDs: [String] { allCases.map(\.productID) }
}
