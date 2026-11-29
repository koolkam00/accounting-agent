import Foundation

/// What the runner has paid for. Ordered: `free < pro`.
public enum Tier: String, Codable, Sendable, CaseIterable, Comparable {
    /// Everything in the free core: filming, analysis, every camera metric, the Focus and the full history.
    case free
    /// An active Formline Pro subscription (or its free trial).
    case pro

    private var rank: Int {
        switch self {
        case .free: 0
        case .pro: 1
        }
    }

    /// `free < pro`.
    public static func < (lhs: Tier, rhs: Tier) -> Bool { lhs.rank < rhs.rank }

    /// True when a runner on this tier may use something that needs `required`.
    public func includes(_ required: Tier) -> Bool { self >= required }
}
