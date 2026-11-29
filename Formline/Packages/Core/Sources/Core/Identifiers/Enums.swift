import Foundation

/// Release a capability belongs to. `[v2]` items are protocols + flags only.
public enum ReleaseStage: String, Codable, Sendable, CaseIterable {
    case mvp
    case v1_1 = "v1.1"
    case v2
}

/// Which way the camera looks at the runner. Metrics are only ever computed for the view that can see them.
public enum CameraView: String, Codable, Sendable, CaseIterable {
    /// Camera perpendicular to travel, lens at hip height.
    case side
    /// Camera directly behind the runner [v1.1].
    case rear
}

public enum CaptureEnvironment: String, Codable, Sendable, CaseIterable {
    case outdoor
    case treadmill
}

public enum BodySide: String, Codable, Sendable, CaseIterable, CodingKeyRepresentable {
    case left
    case right

    public var opposite: BodySide { self == .left ? .right : .left }
}

/// Direction the runner travels (overground) or faces (treadmill) in image space.
public enum TravelDirection: String, Codable, Sendable, CaseIterable {
    case leftToRight
    case rightToLeft

    /// +1 when forward is +x in image space, −1 otherwise.
    public var sign: Double { self == .leftToRight ? 1 : -1 }
}

/// Confidence tier attached to every metric value. Ordered: `notReported < low < medium < high`.
public enum ConfidenceTier: String, Codable, Sendable, CaseIterable, Comparable {
    case notReported
    case low
    case medium
    case high

    private var rank: Int {
        switch self {
        case .notReported: 0
        case .low: 1
        case .medium: 2
        case .high: 3
        }
    }

    public static func < (lhs: ConfidenceTier, rhs: ConfidenceTier) -> Bool { lhs.rank < rhs.rank }

    /// Spec §4.7 thresholds: ≥ 0.75 high, ≥ 0.5 medium, ≥ 0.3 low, otherwise notReported.
    public init(score: Double) {
        if score >= 0.75 { self = .high } else if score >= 0.5 { self = .medium } else if score >= 0.3 { self = .low } else { self = .notReported }
    }
}

/// Where a value sits relative to its reference band (§4.1).
public enum BandStatus: String, Codable, Sendable, CaseIterable {
    /// Inside the band.
    case typical
    /// Outside by ≤ 25 % of the band width.
    case watch
    /// Beyond that.
    case outside
    /// No value, low confidence, or a descriptive metric with no band.
    case notMeasured
}

/// A = consistent across multiple studies. B = associations in some studies, mixed or cross-sectional.
/// C = coaching convention or limited evidence.
public enum EvidenceGrade: String, Codable, Sendable, CaseIterable, Comparable {
    case a = "A"
    case b = "B"
    case c = "C"

    /// A is the strongest grade; `a > b > c`.
    public static func < (lhs: EvidenceGrade, rhs: EvidenceGrade) -> Bool { lhs.strength < rhs.strength }
    public var strength: Int {
        switch self {
        case .a: 3
        case .b: 2
        case .c: 1
        }
    }
}

/// Result of comparing one metric between two sessions using its MDC ("smallest real change").
public enum ComparisonVerdict: String, Codable, Sendable, CaseIterable {
    case realChange
    case withinNoise
    case notComparable
}

/// Descriptive only. No pattern is "correct"; the app never recommends switching.
public enum FootStrikePattern: String, Codable, Sendable, CaseIterable {
    case rearfoot
    case midfoot
    case forefoot
}

/// Frame-rate tier of a clip. Drives confidence caps (§4.2).
public enum FPSTier: String, Codable, Sendable, CaseIterable, Comparable {
    case below60
    case fps60
    case fps120
    case fps240

    public init(fps: Double) {
        // Tolerate nominal rates such as 59.94 / 119.88 / 239.76.
        if fps >= 235 { self = .fps240 } else if fps >= 115 { self = .fps120 } else if fps >= 57 { self = .fps60 } else { self = .below60 }
    }

    private var rank: Int {
        switch self {
        case .below60: 0
        case .fps60: 1
        case .fps120: 2
        case .fps240: 3
        }
    }

    public static func < (lhs: FPSTier, rhs: FPSTier) -> Bool { lhs.rank < rhs.rank }
}

public enum UnitSystem: String, Codable, Sendable, CaseIterable {
    case metric
    case imperial
}

/// §4.1 angle convention. Values are always stored as flexion; this only changes display.
public enum AngleConvention: String, Codable, Sendable, CaseIterable {
    /// 0° = straight (default).
    case flexion
    /// 180° = straight.
    case included
}
