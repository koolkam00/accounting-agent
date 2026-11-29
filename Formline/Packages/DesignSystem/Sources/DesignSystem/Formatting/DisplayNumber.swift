import Core
import Foundation

/// Number wording for components: the text a sighted reader sees and the words VoiceOver speaks.
///
/// Digits and rounding come from Core's `NumberText.fixed` (halves away from zero, never the device locale),
/// so a number reads the same in a component as in any string built with Core's `UnitFormat`. Display
/// conversions (imperial units, angle convention) happen before a number reaches the design system.
///
/// The type is not called `NumberText` because Core has a public type of that name: two public types sharing
/// one name are ambiguous in every file that imports both modules.
public enum DisplayNumber {
    /// Placeholder shown where there is no value: Core's `NumberText.placeholder`, never a zero.
    public static let missing = NumberText.placeholder

    /// Text for display, e.g. `172`, `8.4`, `−2` (with a real minus sign).
    public static func visible(_ value: Double, fractionDigits: Int = 0) -> String {
        guard let parts = parts(value, fractionDigits: fractionDigits) else { return missing }
        return (parts.isNegative ? NumberText.minusSign : "") + parts.digits
    }

    /// Text for VoiceOver, e.g. `172`, `8.4`, `minus 2`.
    public static func spoken(_ value: Double, fractionDigits: Int = 0) -> String {
        guard let parts = parts(value, fractionDigits: fractionDigits) else { return "no value" }
        return (parts.isNegative ? "minus " : "") + parts.digits
    }

    /// A range for display: `162–180`, or `−2 to 8` when a bound is negative (a dash next to a minus is unreadable).
    public static func visibleRange(_ lower: Double, _ upper: Double, fractionDigits: Int = 0) -> String {
        let low = visible(lower, fractionDigits: fractionDigits)
        let high = visible(upper, fractionDigits: fractionDigits)
        let anyNegative = low.hasPrefix(NumberText.minusSign) || high.hasPrefix(NumberText.minusSign)
        return anyNegative ? "\(low) to \(high)" : "\(low)\u{2013}\(high)"
    }

    /// A range for VoiceOver: `162 to 180`.
    public static func spokenRange(_ lower: Double, _ upper: Double, fractionDigits: Int = 0) -> String {
        "\(spoken(lower, fractionDigits: fractionDigits)) to \(spoken(upper, fractionDigits: fractionDigits))"
    }

    /// True when the value rounds to exactly one at this precision (for "1 degree" vs "2 degrees").
    public static func isSingular(_ value: Double, fractionDigits: Int = 0) -> Bool {
        guard let parts = parts(value, fractionDigits: fractionDigits) else { return false }
        return parts.digits == "1"
    }

    /// True when the value, rounded to this precision, has nothing but zeros after the decimal point
    /// (`12`, `12.0`, `12.04` at one digit). False for a value that cannot be formatted.
    public static func isWhole(_ value: Double, fractionDigits: Int) -> Bool {
        guard let parts = parts(value, fractionDigits: fractionDigits) else { return false }
        guard let point = parts.digits.firstIndex(of: ".") else { return true }
        return parts.digits[parts.digits.index(after: point)...].allSatisfy { $0 == "0" }
    }

    /// The fewest extra digits (up to two more) at which a non-zero magnitude stops rounding to zero.
    /// Used so an uncertainty is never shown as "±0".
    public static func digitsAvoidingZero(_ value: Double, fractionDigits: Int) -> Int {
        let base = clampDigits(fractionDigits)
        guard value.isFinite, value != 0 else { return base }
        for digits in base...min(maximumFractionDigits, base + 2) where !roundsToZero(value, fractionDigits: digits) {
            return digits
        }
        return base
    }

    static let maximumFractionDigits = 6

    private static func clampDigits(_ fractionDigits: Int) -> Int {
        min(maximumFractionDigits, max(0, fractionDigits))
    }

    /// True when the value is written as zero at this precision. False for a value that cannot be formatted.
    static func roundsToZero(_ value: Double, fractionDigits: Int) -> Bool {
        guard let parts = parts(value, fractionDigits: fractionDigits) else { return false }
        return isZero(parts.digits)
    }

    private static func isZero(_ digits: String) -> Bool {
        !digits.contains { $0 != "0" && $0 != "." }
    }

    /// The rounded magnitude as digits (from Core) and whether to put a minus in front. A value that rounds
    /// to zero is never negative. `nil` for NaN, infinities and magnitudes Core will not format.
    private static func parts(_ value: Double, fractionDigits: Int) -> (isNegative: Bool, digits: String)? {
        guard value.isFinite else { return nil }
        let digits = NumberText.fixed(abs(value), decimals: clampDigits(fractionDigits))
        guard digits != NumberText.placeholder else { return nil }
        return (value < 0 && !isZero(digits), digits)
    }
}
