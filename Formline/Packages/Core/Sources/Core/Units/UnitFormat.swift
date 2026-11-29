import Foundation

/// Display strings for measured values. Pure functions of their arguments: nothing here reads the device locale,
/// so the same value gives the same text everywhere (see `NumberText`). Numbers and unit words are separated by
/// one ordinary space, except `°` and `%`, which attach to the number. Negative numbers use U+2212 (−).
public enum UnitFormat {
    // MARK: - Generic

    /// A value in a metric's canonical unit, e.g. `"172 spm"`, `"12.5°"`, `"8.4 cm"`, `"18% leg length"`.
    ///
    /// With `system == .imperial` centimetres are converted and shown in inches (`"3.3 in"`); every other unit is
    /// the same in both systems (runners read cadence, angles, milliseconds and m/s identically; for pace use
    /// `pace(metersPerSecond:system:)`).
    /// - Parameter decimals: overrides `unit.displayDecimals`.
    public static func value(_ value: Double, unit: MetricUnit, system: UnitSystem = .metric, decimals: Int? = nil) -> String {
        compose(value, unit: unit, system: system, decimals: decimals, sign: .negativeOnly)
    }

    /// A change in a metric's canonical unit, always signed: `"+14 ms"`, `"−2.5°"`, `"+0.6 cm"`. A change that
    /// rounds to zero is written without a sign (`"0 ms"`).
    ///
    /// For joint angles shown in the included convention, convert the delta first with
    /// `AngleConvention.displayDelta(flexionDelta:)` or call `angleDelta(flexionDelta:convention:decimals:)`.
    public static func signedDelta(_ delta: Double, unit: MetricUnit, system: UnitSystem = .metric, decimals: Int? = nil) -> String {
        compose(delta, unit: unit, system: system, decimals: decimals, sign: .always)
    }

    // MARK: - Pace and speed

    /// Running pace from a speed: `"4:15 /km"` (metric) or `"6:50 /mi"` (imperial). Seconds are rounded to the
    /// nearest whole second and always two digits; minutes are not padded.
    /// A speed that is not positive and finite, or a pace of 100 minutes or slower, gives `"– /km"` / `"– /mi"`.
    public static func pace(metersPerSecond speed: Double, system: UnitSystem) -> String {
        let suffix = system == .metric ? "/km" : "/mi"
        guard let seconds = UnitConversion.paceSeconds(metersPerSecond: speed, system: system) else {
            return NumberText.placeholder + " " + suffix
        }
        let total = seconds.rounded(.toNearestOrAwayFromZero)
        guard total < 6000 else { return NumberText.placeholder + " " + suffix }
        let whole = Int(total)
        let remainder = whole % 60
        return "\(whole / 60):\(remainder < 10 ? "0" : "")\(remainder) \(suffix)"
    }

    /// Speed over the ground: `"14.1 km/h"` (metric) or `"8.8 mph"` (imperial), one decimal.
    public static func speed(metersPerSecond speed: Double, system: UnitSystem) -> String {
        switch system {
        case .metric: NumberText.fixed(UnitConversion.kilometersPerHour(fromMetersPerSecond: speed), decimals: 1) + " km/h"
        case .imperial: NumberText.fixed(UnitConversion.milesPerHour(fromMetersPerSecond: speed), decimals: 1) + " mph"
        }
    }

    // MARK: - Lengths

    /// A short length stored in centimetres: `"8.4 cm"` or `"3.3 in"`.
    public static func length(centimeters: Double, system: UnitSystem, decimals: Int = 1) -> String {
        switch system {
        case .metric: NumberText.fixed(centimeters, decimals: decimals) + " cm"
        case .imperial: NumberText.fixed(UnitConversion.inches(fromCentimeters: centimeters), decimals: decimals) + " in"
        }
    }

    /// A distance stored in metres: `"2.5 m"` or `"8.2 ft"`.
    public static func distance(meters: Double, system: UnitSystem, decimals: Int = 1) -> String {
        switch system {
        case .metric: NumberText.fixed(meters, decimals: decimals) + " m"
        case .imperial: NumberText.fixed(UnitConversion.feet(fromMeters: meters), decimals: decimals) + " ft"
        }
    }

    /// A run distance stored in kilometres: `"21.1 km"` or `"13.1 mi"`.
    public static func distance(kilometers: Double, system: UnitSystem, decimals: Int = 1) -> String {
        switch system {
        case .metric: NumberText.fixed(kilometers, decimals: decimals) + " km"
        case .imperial: NumberText.fixed(UnitConversion.miles(fromKilometers: kilometers), decimals: decimals) + " mi"
        }
    }

    /// Body height stored in centimetres: `"170 cm"` or `"5 ft 7 in"` (rounded to the nearest whole inch).
    public static func height(centimeters: Double, system: UnitSystem) -> String {
        switch system {
        case .metric:
            return NumberText.fixed(centimeters, decimals: 0) + " cm"
        case .imperial:
            let inches = UnitConversion.inches(fromCentimeters: centimeters).rounded(.toNearestOrAwayFromZero)
            guard inches.isFinite, inches >= 0, inches < 1200 else { return NumberText.placeholder }
            let whole = Int(inches)
            return "\(whole / 12) ft \(whole % 12) in"
        }
    }

    /// A length as a percentage of leg length: `"18% leg length"`.
    public static func percentLegLength(_ percent: Double, decimals: Int? = nil) -> String {
        value(percent, unit: .percentLegLength, decimals: decimals)
    }

    /// A length in centimetres as a percentage of the runner's leg length. `nil` when the leg length is unknown
    /// or not positive — the caller hides the figure rather than showing a guess.
    public static func percentLegLength(centimeters: Double, legLengthCentimeters: Double?, decimals: Int? = nil) -> String? {
        guard let legLengthCentimeters,
              let percent = UnitConversion.percentOfLegLength(centimeters: centimeters, legLengthCentimeters: legLengthCentimeters)
        else { return nil }
        return percentLegLength(percent, decimals: decimals)
    }

    // MARK: - Angles

    /// A joint angle stored as flexion, shown in the runner's convention: 15° of flexion is `"15.0°"` (`.flexion`)
    /// or `"165.0°"` (`.included`). Only for metrics where `MetricID.followsAngleConvention` is true; other angles
    /// use `value(_:unit:)` with `.degrees`.
    public static func angle(flexionDegrees: Double, convention: AngleConvention, decimals: Int? = nil) -> String {
        value(convention.displayValue(flexionDegrees: flexionDegrees), unit: .degrees, decimals: decimals)
    }

    /// A change in a joint angle stored as flexion, signed for the runner's convention: 2.5° MORE flexion is
    /// `"+2.5°"` (`.flexion`) or `"−2.5°"` (`.included`).
    public static func angleDelta(flexionDelta: Double, convention: AngleConvention, decimals: Int? = nil) -> String {
        signedDelta(convention.displayDelta(flexionDelta: flexionDelta), unit: .degrees, decimals: decimals)
    }

    // MARK: - Internals

    private static func compose(_ value: Double, unit: MetricUnit, system: UnitSystem, decimals: Int?, sign: NumberText.SignDisplay) -> String {
        let places = decimals ?? unit.displayDecimals
        if unit == .centimeters, system == .imperial {
            return NumberText.fixed(UnitConversion.inches(fromCentimeters: value), decimals: places, sign: sign) + " in"
        }
        return NumberText.fixed(value, decimals: places, sign: sign) + (unit.separatesSymbolWithSpace ? " " : "") + unit.symbol
    }
}
