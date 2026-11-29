import Foundation

/// Numeric unit conversions. Canonical storage units never change (cm, m/s, flexion degrees, %LL — see
/// `MetricID.unit`); these are for display and for values the runner types in.
public enum UnitConversion {
    /// Exact by definition (international yard and pound agreement, 1959).
    public static let centimetersPerInch = 2.54
    /// Exact by definition: 12 inches of 2.54 cm.
    public static let metersPerFoot = 0.3048
    /// Exact by definition: 5280 feet of 0.3048 m.
    public static let metersPerMile = 1609.344
    /// Inches in one foot.
    public static let inchesPerFoot = 12.0

    /// Centimetres → inches.
    public static func inches(fromCentimeters centimeters: Double) -> Double { centimeters / centimetersPerInch }
    /// Inches → centimetres.
    public static func centimeters(fromInches inches: Double) -> Double { inches * centimetersPerInch }

    /// Metres → feet.
    public static func feet(fromMeters meters: Double) -> Double { meters / metersPerFoot }
    /// Feet → metres.
    public static func meters(fromFeet feet: Double) -> Double { feet * metersPerFoot }

    /// Kilometres → statute miles.
    public static func miles(fromKilometers kilometers: Double) -> Double { kilometers * 1000 / metersPerMile }
    /// Statute miles → kilometres.
    public static func kilometers(fromMiles miles: Double) -> Double { miles * metersPerMile / 1000 }

    /// Metres per second → kilometres per hour.
    public static func kilometersPerHour(fromMetersPerSecond speed: Double) -> Double { speed * 3.6 }
    /// Kilometres per hour → metres per second.
    public static func metersPerSecond(fromKilometersPerHour speed: Double) -> Double { speed / 3.6 }
    /// Metres per second → miles per hour.
    public static func milesPerHour(fromMetersPerSecond speed: Double) -> Double { speed * 3600 / metersPerMile }
    /// Miles per hour → metres per second.
    public static func metersPerSecond(fromMilesPerHour speed: Double) -> Double { speed * metersPerMile / 3600 }

    /// Pace in seconds per kilometre (metric) or per mile (imperial). `nil` unless the speed is a positive finite number.
    public static func paceSeconds(metersPerSecond speed: Double, system: UnitSystem) -> Double? {
        guard speed.isFinite, speed > 0 else { return nil }
        return (system == .metric ? 1000 : metersPerMile) / speed
    }

    /// Speed in m/s for a pace given in seconds per kilometre (metric) or per mile (imperial).
    /// `nil` unless the pace is a positive finite number.
    public static func metersPerSecond(paceSeconds pace: Double, system: UnitSystem) -> Double? {
        guard pace.isFinite, pace > 0 else { return nil }
        return (system == .metric ? 1000 : metersPerMile) / pace
    }

    /// A length as a percentage of leg length (%LL): `100 · length / legLength`.
    /// `nil` unless the leg length is a positive finite number and the length is finite.
    public static func percentOfLegLength(centimeters: Double, legLengthCentimeters: Double) -> Double? {
        guard centimeters.isFinite, legLengthCentimeters.isFinite, legLengthCentimeters > 0 else { return nil }
        return 100 * centimeters / legLengthCentimeters
    }

    /// Inverse of `percentOfLegLength`: centimetres for a %LL value.
    public static func centimeters(fromPercentOfLegLength percent: Double, legLengthCentimeters: Double) -> Double? {
        guard percent.isFinite, legLengthCentimeters.isFinite, legLengthCentimeters > 0 else { return nil }
        return percent * legLengthCentimeters / 100
    }
}
