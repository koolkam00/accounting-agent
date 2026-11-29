import Core
import Foundation

/// The "± band" next to a value: its 95 % interval, or a fixed estimate such as S8's "Estimate ±17 ms" at 60 fps.
public struct IntervalTextModel: Sendable, Equatable {
    /// How the interval is written.
    public enum Kind: Sendable, Equatable {
        /// Shown as "±3 spm".
        case plusMinus(halfWidth: Double)
        /// Shown as "169–175 spm".
        case range(ValueInterval)
    }

    public var kind: Kind
    public var unit: UnitText
    public var fractionDigits: Int
    /// Optional lead-in, e.g. "Estimate".
    public var prefix: String?

    /// Prefer the `plusMinus` and `range` factories.
    public init(kind: Kind, unit: UnitText, fractionDigits: Int = 0, prefix: String? = nil) {
        self.kind = kind
        self.unit = unit
        self.fractionDigits = fractionDigits
        self.prefix = prefix
    }

    /// "±" half the width of a 95 % interval (`MetricValue.interval95`).
    public static func plusMinus(interval95: ValueInterval, unit: UnitText, fractionDigits: Int = 0, prefix: String? = nil) -> IntervalTextModel {
        IntervalTextModel(kind: .plusMinus(halfWidth: interval95.width / 2), unit: unit, fractionDigits: fractionDigits, prefix: prefix)
    }

    /// "±" a known half-width.
    public static func plusMinus(_ halfWidth: Double, unit: UnitText, fractionDigits: Int = 0, prefix: String? = nil) -> IntervalTextModel {
        IntervalTextModel(kind: .plusMinus(halfWidth: abs(halfWidth)), unit: unit, fractionDigits: fractionDigits, prefix: prefix)
    }

    /// Lower and upper bound spelled out.
    public static func range(_ interval: ValueInterval, unit: UnitText, fractionDigits: Int = 0, prefix: String? = nil) -> IntervalTextModel {
        IntervalTextModel(kind: .range(interval), unit: unit, fractionDigits: fractionDigits, prefix: prefix)
    }

    /// False when there is nothing honest to show: a bound that is not a finite number, or an interval with no
    /// width (also one that would still be written as "±0" with two extra decimals). A "±0" claims a precision
    /// no measurement has, so `IntervalText` and `MetricRow` show nothing instead.
    public var isDisplayable: Bool {
        switch kind {
        case .plusMinus(let halfWidth):
            guard halfWidth.isFinite, halfWidth != 0 else { return false }
            let digits = DisplayNumber.digitsAvoidingZero(halfWidth, fractionDigits: fractionDigits)
            return !DisplayNumber.roundsToZero(halfWidth, fractionDigits: digits)
        case .range(let interval):
            return interval.lower.isFinite && interval.upper.isFinite && interval.upper > interval.lower
        }
    }

    /// Text for display: "±3 spm", "Estimate ±17 ms", "169–175 spm".
    public var text: String {
        let body: String
        switch kind {
        case .plusMinus(let halfWidth):
            let digits = DisplayNumber.digitsAvoidingZero(halfWidth, fractionDigits: fractionDigits)
            body = "±" + unit.visible(DisplayNumber.visible(abs(halfWidth), fractionDigits: digits))
        case .range(let interval):
            body = unit.visible(DisplayNumber.visibleRange(interval.lower, interval.upper, fractionDigits: fractionDigits))
        }
        return withPrefix(body)
    }

    /// Text for VoiceOver: "plus or minus 3 steps per minute", "169 to 175 steps per minute".
    public var accessibilityLabel: String {
        let body: String
        switch kind {
        case .plusMinus(let halfWidth):
            let digits = DisplayNumber.digitsAvoidingZero(halfWidth, fractionDigits: fractionDigits)
            body = "plus or minus " + unit.spoken(abs(halfWidth), fractionDigits: digits)
        case .range(let interval):
            body = unit.spoken(DisplayNumber.spokenRange(interval.lower, interval.upper, fractionDigits: fractionDigits), isSingular: false)
        }
        return withPrefix(body)
    }

    private func withPrefix(_ body: String) -> String {
        guard let prefix, !prefix.isEmpty else { return body }
        return prefix + " " + body
    }
}
