import Core
import Foundation

/// Everything `BandGauge` draws and says, worked out without SwiftUI so it can be unit-tested.
///
/// The gauge is a range bar: the primary band is a filled segment, the value is a marker, and an optional
/// secondary band (the population band once a personal baseline exists, §4.1) is a bracket underneath.
/// Numbers are drawn as given; apply unit and angle-convention conversions before building the model.
public struct BandGaugeModel: Sendable, Equatable {
    /// `nil` draws the band with no marker and reads "Not measured".
    public var value: Double?
    public var primaryBand: ValueInterval
    /// Whose band the primary one is. Decides the wording ("typical band" / "your usual band").
    public var primarySource: BandSource
    public var secondaryBand: ValueInterval?
    public var unit: UnitText
    public var fractionDigits: Int

    /// Numbers must already be in the units and angle convention the runner sees.
    public init(value: Double?, primaryBand: ValueInterval, primarySource: BandSource = .population,
                secondaryBand: ValueInterval? = nil, unit: UnitText, fractionDigits: Int = 0) {
        self.value = value.flatMap { $0.isFinite ? $0 : nil }
        self.primaryBand = primaryBand
        self.primarySource = primarySource
        self.secondaryBand = secondaryBand
        self.unit = unit
        self.fractionDigits = fractionDigits
    }

    /// Builds the model from a metric in canonical units.
    ///
    /// `nil` when the metric has no band, and also when its value is low-confidence: drawing such a value
    /// against a band would be the status judgement that §4.1 withholds from it ("low-confidence values never
    /// get a status chip"). A value that is not reported gives a gauge with the band and no marker.
    ///
    /// - Parameter fractionDigits: Defaults to Core's precision for the metric's unit
    ///   (`MetricUnit.displayDecimals`), so the gauge and a row formatted with Core's `UnitFormat` show the
    ///   same number.
    public init?(_ metricValue: MetricValue, fractionDigits: Int? = nil) {
        guard let band = metricValue.band else { return nil }
        if metricValue.isReported, metricValue.confidence.tier < .medium { return nil }
        self.init(value: metricValue.isReported ? metricValue.value : nil,
                  primaryBand: band.primary, primarySource: band.source, secondaryBand: band.secondary,
                  unit: UnitText(metric: metricValue.metric),
                  fractionDigits: fractionDigits ?? metricValue.metric.unit.displayDecimals)
    }

    // MARK: Geometry

    /// Share of the bar left empty beyond the outermost thing drawn, on each side.
    public static let domainPadding = 0.15

    /// The value range the bar spans: everything drawn (both bands and the value) plus padding,
    /// so the marker can never fall off the end.
    public var domain: ValueInterval {
        var lower = primaryBand.lower
        var upper = primaryBand.upper
        if let secondaryBand {
            lower = min(lower, secondaryBand.lower)
            upper = max(upper, secondaryBand.upper)
        }
        if let value {
            lower = min(lower, value)
            upper = max(upper, value)
        }
        let span = upper - lower
        let padding = span > 0 ? span * Self.domainPadding : max(1, abs(upper) * Self.domainPadding)
        return ValueInterval(lower: lower - padding, upper: upper + padding)
    }

    /// Position of `x` along the bar, 0 at the leading end and 1 at the trailing end, clamped.
    public func fraction(for x: Double) -> Double {
        let domain = self.domain
        guard domain.width > 0, x.isFinite else { return 0.5 }
        return min(1, max(0, (x - domain.lower) / domain.width))
    }

    /// Where the marker sits along the bar; `nil` when there is no value.
    public var valueFraction: Double? { value.map(fraction(for:)) }

    /// Where the band segment starts and ends along the bar.
    public var primaryFractions: ClosedRange<Double> {
        fractions(for: primaryBand)
    }

    /// Where the secondary band's bracket starts and ends; `nil` when there is none.
    public var secondaryFractions: ClosedRange<Double>? {
        secondaryBand.map(fractions(for:))
    }

    /// Ordered explicitly: a band with an infinite or non-numeric limit must not be able to form an inverted
    /// range, which would trap.
    private func fractions(for band: ValueInterval) -> ClosedRange<Double> {
        let start = fraction(for: band.lower)
        let end = fraction(for: band.upper)
        return min(start, end)...max(start, end)
    }

    // MARK: Text

    /// "172 spm"; `nil` when there is no value.
    public var valueText: String? {
        value.map { unit.visible($0, fractionDigits: fractionDigits) }
    }

    /// "Typical band 162–180 spm" or "Your usual band 165–176 spm".
    public var primaryCaption: String {
        Self.visibleName(for: primarySource, isPrimary: true) + " " + rangeText(primaryBand)
    }

    /// Caption for the bracket, e.g. "Runners at your pace 162–180 spm".
    public var secondaryCaption: String? {
        secondaryBand.map { Self.visibleName(for: secondarySource, isPrimary: false) + " " + rangeText($0) }
    }

    /// What VoiceOver reads as the gauge's value, e.g. "172 steps per minute, typical band 162 to 180".
    public var accessibilityValue: String {
        var parts = [value.map { unit.spoken($0, fractionDigits: fractionDigits) } ?? "Not measured"]
        parts.append(Self.spokenName(for: primarySource, isPrimary: true) + " " + spokenRange(primaryBand))
        if let secondaryBand {
            parts.append(Self.spokenName(for: secondarySource, isPrimary: false) + " " + spokenRange(secondaryBand))
        }
        return Sentences.list(parts)
    }

    /// The secondary band is always the other kind of band.
    private var secondarySource: BandSource {
        primarySource == .population ? .personal : .population
    }

    /// Decimals for a band's limits: none when both limits are whole numbers at the model's precision, so a
    /// band reads "3–12°" and "3 to 12" rather than "3.0–12.0°"; otherwise the same precision as the value.
    func limitDigits(for band: ValueInterval) -> Int {
        let whole = DisplayNumber.isWhole(band.lower, fractionDigits: fractionDigits)
            && DisplayNumber.isWhole(band.upper, fractionDigits: fractionDigits)
        return whole ? 0 : fractionDigits
    }

    private func rangeText(_ band: ValueInterval) -> String {
        unit.visible(DisplayNumber.visibleRange(band.lower, band.upper, fractionDigits: limitDigits(for: band)))
    }

    private func spokenRange(_ band: ValueInterval) -> String {
        DisplayNumber.spokenRange(band.lower, band.upper, fractionDigits: limitDigits(for: band))
    }

    private static func visibleName(for source: BandSource, isPrimary: Bool) -> String {
        switch (source, isPrimary) {
        case (.population, true): "Typical band"
        case (.population, false): "Runners at your pace"
        case (.personal, _): "Your usual band"
        }
    }

    private static func spokenName(for source: BandSource, isPrimary: Bool) -> String {
        switch (source, isPrimary) {
        case (.population, true): "typical band"
        case (.population, false): "typical band for runners at your pace"
        case (.personal, _): "your usual band"
        }
    }
}
