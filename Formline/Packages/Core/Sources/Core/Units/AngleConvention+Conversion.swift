import Foundation

/// §4.1: joint angles are STORED as flexion (0° = straight) and may be SHOWN as the included angle
/// (180° = straight). `included = 180 − flexion`.
extension AngleConvention {
    /// The number to show for a stored flexion angle.
    public func displayValue(flexionDegrees: Double) -> Double {
        self == .flexion ? flexionDegrees : 180 - flexionDegrees
    }

    /// The stored flexion angle for a number shown (or typed) in this convention. The map is its own inverse.
    public func flexionDegrees(displayValue: Double) -> Double {
        self == .flexion ? displayValue : 180 - displayValue
    }

    /// The change to show for a change in flexion. The constant 180 cancels, so only the SIGN flips for the
    /// included convention: 3° more flexion is an included angle 3° smaller.
    public func displayDelta(flexionDelta: Double) -> Double {
        self == .flexion ? flexionDelta : -flexionDelta
    }

    /// A flexion band in this convention. For `.included` the ends swap (`10…25` flexion is `155…170` included).
    public func displayInterval(flexion interval: ValueInterval) -> ValueInterval {
        ValueInterval(lower: displayValue(flexionDegrees: interval.lower), upper: displayValue(flexionDegrees: interval.upper))
    }
}

extension MetricID {
    /// True for the metrics that are a joint's bend, the only angles the `AngleConvention` setting applies to:
    /// knee flexion at landing (S4), peak stance knee flexion (S5) and the rear-view knee line (R2).
    /// Segment tilts measured against gravity or the ground (S3, S6, S9, S10, R1), the neck observation and the
    /// elbow RANGE have no "straight = 180°" reading and are shown the same way in both conventions.
    public var followsAngleConvention: Bool {
        switch self {
        case .kneeFlexionAtIC, .peakStanceKneeFlexion, .kneeFrontalAngleLeft, .kneeFrontalAngleRight: true
        default: false
        }
    }
}
