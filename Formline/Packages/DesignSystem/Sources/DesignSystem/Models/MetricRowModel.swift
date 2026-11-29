import Core
import Foundation

/// The content of a `MetricRow`, with the honesty rules applied in one place:
/// - a value that is not reported shows a dash, never a number (contract B3);
/// - a low-confidence value keeps its number but never gets a status chip (§4.1).
public struct MetricRowModel: Sendable, Equatable {
    /// Metric name, e.g. `MetricID.displayName`.
    public var name: String
    /// The formatted value without its unit, e.g. "172". `nil` when there is nothing to show.
    public var valueText: String?
    /// Unit as displayed, e.g. "spm". May be empty.
    public var unitText: String
    /// Value and unit as spoken, e.g. "172 steps per minute". Defaults to the displayed text.
    public var spokenValue: String?
    public var confidence: ConfidenceTier
    /// Band status, if the metric has a band.
    public var status: BandStatus?
    /// Whose band the status is judged against (changes the chip wording).
    public var bandSource: BandSource
    public var interval: IntervalTextModel?

    /// For values that are already formatted, or are not plain numbers (a pace, a foot-strike pattern).
    public init(name: String, valueText: String?, unitText: String, spokenValue: String? = nil,
                confidence: ConfidenceTier, status: BandStatus? = nil, bandSource: BandSource = .population,
                interval: IntervalTextModel? = nil) {
        self.name = name
        self.valueText = valueText
        self.unitText = unitText
        self.spokenValue = spokenValue
        self.confidence = confidence
        self.status = status
        self.bandSource = bandSource
        self.interval = interval
    }

    /// Numeric convenience: formats the number and derives the spoken form from the unit.
    public init(name: String, value: Double?, unit: UnitText, fractionDigits: Int = 0,
                confidence: ConfidenceTier, status: BandStatus? = nil, bandSource: BandSource = .population,
                interval: IntervalTextModel? = nil) {
        let finite = value.flatMap { $0.isFinite ? $0 : nil }
        self.init(name: name,
                  valueText: finite.map { DisplayNumber.visible($0, fractionDigits: fractionDigits) },
                  unitText: unit.symbol,
                  spokenValue: finite.map { unit.spoken($0, fractionDigits: fractionDigits) },
                  confidence: confidence, status: status, bandSource: bandSource, interval: interval)
    }

    /// True when a number may be shown.
    public var isReported: Bool {
        confidence != .notReported && valueText?.isEmpty == false
    }

    /// The number to draw, or a dash.
    public var displayedValueText: String {
        isReported ? (valueText ?? DisplayNumber.missing) : DisplayNumber.missing
    }

    /// The unit to draw; empty when there is no number to attach it to.
    public var displayedUnitText: String {
        isReported ? unitText : ""
    }

    /// True for units written against the number ("8°", "42%", "18% leg length"), so the row leaves no gap
    /// between the two. The same rule as `UnitText.attachesToNumber` and Core's `UnitFormat`.
    public var attachesUnitToValue: Bool {
        UnitText(symbol: displayedUnitText, spokenSingular: "", spokenPlural: "").attachesToNumber
    }

    /// The tier to badge. A missing value is always shown as not reported.
    public var displayedConfidence: ConfidenceTier {
        isReported ? confidence : .notReported
    }

    /// The status to chip, or `nil` for no chip: only at medium confidence or better, and never "not measured".
    public var displayedStatus: BandStatus? {
        guard isReported, confidence >= .medium, let status, status != .notMeasured else { return nil }
        return status
    }

    /// The interval to show: hidden together with the value, and when it has no width to show
    /// (`IntervalTextModel.isDisplayable`), so a row never reads "±0".
    public var displayedInterval: IntervalTextModel? {
        guard isReported, let interval, interval.isDisplayable else { return nil }
        return interval
    }

    /// VoiceOver label: the metric's name.
    public var accessibilityLabel: String { name }

    /// Everything a sighted reader gets from the row, in one phrase:
    /// "172 steps per minute, plus or minus 3 steps per minute, High confidence, Typical for your pace".
    public var accessibilityValue: String {
        guard isReported else { return StatusStyle.confidence(.notReported).accessibilityLabel }
        var parts: [String] = []
        if let spokenValue, !spokenValue.isEmpty {
            parts.append(spokenValue)
        } else {
            parts.append(unitText.isEmpty ? displayedValueText : displayedValueText + " " + unitText)
        }
        if let displayedInterval { parts.append(displayedInterval.accessibilityLabel) }
        parts.append(StatusStyle.confidence(confidence).accessibilityLabel)
        if let displayedStatus {
            parts.append(StatusStyle.band(displayedStatus, source: bandSource).accessibilityLabel)
        }
        return Sentences.list(parts)
    }
}
