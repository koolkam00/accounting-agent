import Foundation

/// Locale-independent number-to-text conversion. Formline's copy is English-only until the `localization` flag
/// ships, so numbers must look the same on every device: no `NumberFormatter`, no `String(format:)`, no
/// `MeasurementFormatter` — their output follows the device locale (decimal comma, grouping, digit shapes).
public enum NumberText {
    /// U+2212 MINUS SIGN. Negative numbers never use the ASCII hyphen-minus, which reads as a dash.
    public static let minusSign = "\u{2212}"
    /// ASCII plus, written in front of positive changes (`SignDisplay.always`).
    public static let plusSign = "+"
    /// U+2013 EN DASH, shown in place of a number that does not exist (non-finite input).
    public static let placeholder = "\u{2013}"

    /// Which numbers carry a sign.
    public enum SignDisplay: Sendable {
        /// `−2.5`, `2.5`, `0`
        case negativeOnly
        /// `−2.5`, `+2.5`, `0` — for changes.
        case always
    }

    /// Fixed-point text with exactly `decimals` digits after a "." (none, and no point, for 0).
    ///
    /// - Rounding: `|value| · 10^decimals` is computed in double precision and rounded to the nearest integer,
    ///   halves away from zero: `2.5 → "3"`, `0.125 → "0.13"`, `8.45 → "8.5"`, `2.675 → "2.68"`. (The last two are
    ///   not exact halves in binary, but the multiplication lands on the half, so short decimals round the way a
    ///   reader expects. This is not guaranteed for every conceivable value.)
    /// - A value that rounds to zero is written without any sign (`"0.0"`, never `"−0.0"` or `"+0.0"`).
    /// - No grouping separators. `decimals` is clamped to 0…9.
    /// - Non-finite values, and magnitudes of 10¹⁵ or more, give `placeholder`. So does a value whose scaled form
    ///   `|value| · 10^decimals` reaches 1.8·10¹⁹ (only possible with 5 or more decimals on values above 10⁹).
    public static func fixed(_ value: Double, decimals: Int, sign: SignDisplay = .negativeOnly) -> String {
        let places = min(9, max(0, decimals))
        var scale: UInt64 = 1
        for _ in 0..<places { scale *= 10 }
        guard value.isFinite, abs(value) < 1e15 else { return placeholder }
        let scaled = (abs(value) * Double(scale)).rounded(.toNearestOrAwayFromZero)
        guard scaled < 1.8e19 else { return placeholder }
        let total = UInt64(scaled)
        var text = String(total / scale)
        if places > 0 {
            let fraction = String(total % scale)
            text += "." + String(repeating: "0", count: places - fraction.count) + fraction
        }
        guard total != 0 else { return text }
        if value < 0 { return minusSign + text }
        return sign == .always ? plusSign + text : text
    }
}
