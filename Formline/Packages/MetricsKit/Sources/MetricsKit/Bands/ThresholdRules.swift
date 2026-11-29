import Core
import Foundation

/// Which side of a threshold triggers a rule.
public enum ThresholdComparison: String, Codable, Sendable, CaseIterable {
    case above
    case below

    /// Strict comparison: a value exactly on the threshold does not trigger.
    public func matches(_ value: Double, threshold: Double) -> Bool {
        switch self {
        case .above: value > threshold
        case .below: value < threshold
        }
    }
}

/// A flag attached to a value beyond a threshold, e.g. S2 "> 30 % flagged", S3 "> 12° reaching", S4 "< 8° stiff".
public struct AnnotationRule: Codable, Sendable, Equatable {
    /// The annotations a threshold can produce (the payload-free cases of `MetricAnnotation`).
    public enum Kind: String, Codable, Sendable, CaseIterable {
        case flaggedOverstride
        case reaching
        case stiffLanding
        case backwardLean
        case crossover

        public var annotation: MetricAnnotation {
            switch self {
            case .flaggedOverstride: .flaggedOverstride
            case .reaching: .reaching
            case .stiffLanding: .stiffLanding
            case .backwardLean: .backwardLean
            case .crossover: .crossover
            }
        }
    }

    public var annotation: Kind
    public var when: ThresholdComparison
    public var threshold: Double

    public init(annotation: Kind, when: ThresholdComparison, threshold: Double) {
        self.annotation = annotation
        self.when = when
        self.threshold = threshold
    }
}

/// A status forced by a threshold regardless of the band, e.g. S6 "backward → watch".
public struct StatusOverride: Codable, Sendable, Equatable {
    public var when: ThresholdComparison
    public var threshold: Double
    public var status: BandStatus

    public init(when: ThresholdComparison, threshold: Double, status: BandStatus) {
        self.when = when
        self.threshold = threshold
        self.status = status
    }
}

/// "Smallest real change" prior: one number, or one per frame-rate tier (S8: 8 ms at 240 fps, 12 ms at 120 fps).
public struct MinimumDetectableChangePrior: Codable, Sendable, Equatable {
    public var allFrameRates: Double?
    /// Keys are `FPSTier` raw values. A tier that is absent has no prior.
    public var byFrameRate: [String: Double]?

    public init(allFrameRates: Double? = nil, byFrameRate: [String: Double]? = nil) {
        self.allFrameRates = allFrameRates
        self.byFrameRate = byFrameRate
    }

    /// The prior for a frame-rate tier: the tier's own number, else the general one, else `nil`.
    public func value(for tier: FPSTier) -> Double? {
        byFrameRate?[tier.rawValue] ?? allFrameRates
    }
}

/// S9 pattern thresholds: rearfoot above `rearfootAbove`, forefoot below `forefootBelow`, midfoot in between
/// (both edges count as midfoot).
public struct FootStrikeThresholds: Codable, Sendable, Equatable {
    public var rearfootAbove: Double
    public var forefootBelow: Double

    public init(rearfootAbove: Double, forefootBelow: Double) {
        self.rearfootAbove = rearfootAbove
        self.forefootBelow = forefootBelow
    }

    /// The pattern for a strike angle (standing angle already subtracted). Descriptive only.
    public func pattern(forStrikeAngle degrees: Double) -> FootStrikePattern {
        if degrees > rearfootAbove { return .rearfoot }
        if degrees < forefootBelow { return .forefoot }
        return .midfoot
    }

    /// Width of the midfoot interval, degrees.
    public var midfootWidth: Double { rearfootAbove - forefootBelow }
}
