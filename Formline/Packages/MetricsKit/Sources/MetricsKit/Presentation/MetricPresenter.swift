import Core
import Foundation

/// Turns metric values into the exact strings shown to the runner. Pure: the same value and preferences always
/// give the same strings, on every device (all numbers go through Core's locale-independent `UnitFormat`).
///
/// - **Rounding** follows `MetricUnit.displayDecimals` (no more digits than the measurement supports).
/// - **Angle convention.** Joint angles (S4, S5; `MetricID.followsAngleConvention`) are stored as flexion and
///   shown as the included angle (180° = straight) when the setting says so — values, bands and the sign of
///   changes. Lean and tilt angles (S3, S6, S9) read the same in both conventions.
/// - **Imperial.** Centimetres become inches; speed gains a pace per mile. Cadence, angles, milliseconds and
///   percentages are the same in both systems.
public struct MetricPresenter: Sendable {
    public let preferences: DisplayPreferences
    private let bands: BandsCatalog?

    /// Without the catalog the band text does not claim that any band is pace-specific.
    public init(preferences: DisplayPreferences) {
        self.preferences = preferences
        bands = nil
    }

    /// With the catalog the band text can say which bands move with pace ("typical for runners at your pace").
    public init(preferences: DisplayPreferences, bands: BandsCatalog) {
        self.preferences = preferences
        self.bands = bands
    }

    // MARK: - One value

    /// Every string for one metric value. A value that is not reported has no value, interval, band or status
    /// text — only its confidence label and reasons.
    public func present(_ value: MetricValue) -> MetricPresentation {
        let metric = value.metric
        let reported = value.isReported ? value.value : nil
        let valueText = reported.map { text($0, for: metric) }
        let estimate = value.annotations.compactMap { annotation -> Double? in
            if case .estimatePlusMinus(let amount) = annotation { return amount }
            return nil
        }.first
        var intervalText: String?
        if reported != nil {
            if let estimate {
                intervalText = "Estimate ±" + magnitude(estimate, for: metric)
            } else if let interval = value.interval95 {
                intervalText = "±" + halfWidthText(interval.width / 2, for: metric)
            }
        }
        var secondaryText: String?
        if let reported {
            if metric == .speed {
                secondaryText = UnitFormat.pace(metersPerSecond: reported, system: preferences.units)
            } else if let centimeters = value.secondaryValue {
                secondaryText = UnitFormat.length(centimeters: centimeters, system: preferences.units)
            }
        }
        let usesDefaultSpeed = value.annotations.contains(.defaultSpeedBand)
        var bandText: String?
        var secondaryBandText: String?
        if let band = value.band, reported != nil {
            switch band.source {
            case .population:
                bandText = populationPrefix(for: metric, usesDefaultSpeed: usesDefaultSpeed) + rangeText(band.primary, for: metric)
            case .personal:
                bandText = "Your usual range: " + rangeText(band.primary, for: metric)
                if let population = band.secondary {
                    secondaryBandText = populationPrefix(for: metric, usesDefaultSpeed: usesDefaultSpeed) + rangeText(population, for: metric)
                }
            }
        }
        let statusText = value.showsStatus ? MetricCopy.label(for: value.status, source: value.band?.source ?? .population) : nil
        let confidenceText = MetricCopy.label(for: value.confidence.tier)
        let reasonTexts = value.confidence.reasons.map { MetricCopy.text(for: $0) }
        // The estimate already appears as the interval; do not say it twice.
        let annotationTexts = value.annotations.filter { annotation in
            if case .estimatePlusMinus = annotation { return false }
            return true
        }.map { MetricCopy.text(for: $0) }
        let gradeText = value.band.flatMap { $0.grades.isEmpty ? nil : "Evidence grade " + $0.gradeLabel }
        let conventionNote = metric.followsAngleConvention ? MetricCopy.note(for: preferences.angleConvention) : nil

        var spoken: [String] = []
        if let valueText {
            spoken.append("\(MetricCopy.title(for: metric)): \(valueText)")
            if let intervalText { spoken.append(Self.spoken(interval: intervalText)) }
            if let secondaryText { spoken.append(secondaryText) }
            if let statusText { spoken.append(statusText) }
            spoken.append(contentsOf: annotationTexts)
        } else {
            spoken.append("\(MetricCopy.title(for: metric)): \(confidenceText.lowercased())")
        }
        if valueText != nil { spoken.append(confidenceText) }
        spoken.append(contentsOf: reasonTexts)

        return MetricPresentation(metric: metric, title: MetricCopy.title(for: metric), valueText: valueText,
                                  numberText: reported.map { number($0, for: metric) }, unitText: reported == nil ? nil : unitText(for: metric),
                                  intervalText: intervalText, secondaryText: secondaryText, bandText: bandText,
                                  secondaryBandText: secondaryBandText, statusText: statusText, confidenceText: confidenceText,
                                  reasonTexts: reasonTexts, annotationTexts: annotationTexts, evidenceGradeText: gradeText,
                                  conventionNote: conventionNote, spokenSummary: Self.sentences(spoken))
    }

    /// `present(_:)` for a whole session, in the order given.
    public func present(_ values: [MetricValue]) -> [MetricPresentation] {
        values.map(present)
    }

    // MARK: - Comparison

    /// Before, after, signed change, smallest real change and verdict for one compared metric.
    public func present(_ comparison: MetricComparison) -> ComparisonPresentation {
        let metric = comparison.metric
        let explanation = comparison.verdict.map { MetricCopy.explanation(for: $0) } ?? MetricCopy.noVerdict
        return ComparisonPresentation(
            metric: metric,
            title: MetricCopy.title(for: metric),
            beforeText: comparison.before.map { text($0, for: metric) },
            afterText: comparison.after.map { text($0, for: metric) },
            deltaText: comparison.delta.map { deltaText($0, for: metric) },
            minimumDetectableChangeText: comparison.minimumDetectableChange.map { "Smallest real change: " + magnitude($0, for: metric) },
            verdictText: comparison.verdict.map { MetricCopy.label(for: $0) },
            verdictExplanation: explanation)
    }

    // MARK: - Pieces

    /// A value in the runner's units and angle convention: "172 spm", "165.0°", "3.3 in".
    public func text(_ value: Double, for metric: MetricID) -> String {
        if metric.followsAngleConvention {
            return UnitFormat.angle(flexionDegrees: value, convention: preferences.angleConvention)
        }
        return UnitFormat.value(value, unit: metric.unit, system: preferences.units)
    }

    /// A signed change: "+14 ms". For joint angles in the included convention the sign flips with the display.
    public func deltaText(_ delta: Double, for metric: MetricID) -> String {
        if metric.followsAngleConvention {
            return UnitFormat.angleDelta(flexionDelta: delta, convention: preferences.angleConvention)
        }
        return UnitFormat.signedDelta(delta, unit: metric.unit, system: preferences.units)
    }

    /// An unsigned size (an MDC, an interval half-width). The angle convention never changes a size.
    public func magnitude(_ amount: Double, for metric: MetricID) -> String {
        UnitFormat.value(abs(amount), unit: metric.unit, system: preferences.units)
    }

    /// A band as "162–180 spm", in the runner's units and convention (an included-angle band swaps its ends).
    public func rangeText(_ interval: ValueInterval, for metric: MetricID) -> String {
        let shown = metric.followsAngleConvention ? preferences.angleConvention.displayInterval(flexion: interval) : interval
        let imperialLength = metric.unit == .centimeters && preferences.units == .imperial
        let lower = imperialLength ? UnitConversion.inches(fromCentimeters: shown.lower) : shown.lower
        let upper = imperialLength ? UnitConversion.inches(fromCentimeters: shown.upper) : shown.upper
        // Whole-number edges are written without decimals ("0–8°"), anything else with the unit's decimals.
        let whole = lower == lower.rounded() && upper == upper.rounded()
        let decimals = whole ? 0 : max(metric.unit.displayDecimals, imperialLength ? 1 : 0)
        let separator = lower < 0 || upper < 0 ? " to " : "–"
        let unit = unitText(for: metric)
        let spacing = metric.unit.separatesSymbolWithSpace ? " " : ""
        return NumberText.fixed(lower, decimals: decimals) + separator + NumberText.fixed(upper, decimals: decimals) + spacing + unit
    }

    private func number(_ value: Double, for metric: MetricID) -> String {
        if metric.followsAngleConvention {
            return NumberText.fixed(preferences.angleConvention.displayValue(flexionDegrees: value), decimals: metric.unit.displayDecimals)
        }
        if metric.unit == .centimeters, preferences.units == .imperial {
            return NumberText.fixed(UnitConversion.inches(fromCentimeters: value), decimals: metric.unit.displayDecimals)
        }
        return NumberText.fixed(value, decimals: metric.unit.displayDecimals)
    }

    private func unitText(for metric: MetricID) -> String {
        metric.unit == .centimeters && preferences.units == .imperial ? "in" : metric.unit.symbol
    }

    /// Half-width of an interval. When it would round to zero although it is not zero, one more decimal is
    /// shown, so a real interval never reads "±0".
    private func halfWidthText(_ halfWidth: Double, for metric: MetricID) -> String {
        let decimals = metric.unit.displayDecimals
        let shown = metric.unit == .centimeters && preferences.units == .imperial ? UnitConversion.inches(fromCentimeters: halfWidth) : halfWidth
        var scale = 1.0
        for _ in 0..<decimals { scale *= 10 }
        let roundsToZero = (abs(shown) * scale).rounded(.toNearestOrAwayFromZero) == 0
        let places = roundsToZero && shown != 0 ? decimals + 1 : decimals
        return UnitFormat.value(abs(halfWidth), unit: metric.unit, system: preferences.units, decimals: places)
    }

    private func populationPrefix(for metric: MetricID, usesDefaultSpeed: Bool) -> String {
        if usesDefaultSpeed { return "Typical at an easy pace (your speed is unknown): " }
        if bands?.isSpeedAware(metric) == true { return "Typical for runners at your pace: " }
        return "Typical range: "
    }

    /// "±2 spm" → "Plus or minus 2 spm"; "Estimate ±17 ms" → "Estimate plus or minus 17 ms".
    private static func spoken(interval text: String) -> String {
        if text.hasPrefix("±") { return "Plus or minus " + text.dropFirst() }
        return text.replacingOccurrences(of: "±", with: "plus or minus ")
    }

    private static func sentences(_ fragments: [String]) -> String {
        fragments
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .map { fragment in
                guard let last = fragment.last else { return fragment }
                return ".!?".contains(last) ? fragment : fragment + "."
            }
            .joined(separator: " ")
    }
}
