import Core
import Foundation

/// A unit as shown ("spm") and as spoken ("steps per minute"). VoiceOver cannot be trusted to expand
/// abbreviations such as "spm" or "% leg length", so components always speak the long form.
public struct UnitText: Sendable, Equatable, Hashable {
    /// Short form for display, e.g. "spm", "°", "ms". May be empty for unitless values.
    public var symbol: String
    /// Spoken after exactly one, e.g. "degree".
    public var spokenSingular: String
    /// Spoken after any other number, e.g. "degrees".
    public var spokenPlural: String

    /// A unit that is not one of Core's canonical ones, e.g. inches or minutes per mile.
    public init(symbol: String, spokenSingular: String, spokenPlural: String) {
        self.symbol = symbol
        self.spokenSingular = spokenSingular
        self.spokenPlural = spokenPlural
    }

    /// The canonical unit of a metric: symbol from Core (`MetricID.unitSymbol`), spoken form from this package.
    /// For converted values (inches, min/mi) build a `UnitText` with the converted unit instead.
    public init(metric: MetricID) {
        let spoken = Self.spokenNames(for: metric.unit)
        self.init(symbol: metric.unitSymbol, spokenSingular: spoken.singular, spokenPlural: spoken.plural)
    }

    /// A unitless value.
    public static let none = UnitText(symbol: "", spokenSingular: "", spokenPlural: "")

    /// Spoken names for Core's canonical units.
    public static func spokenNames(for unit: MetricUnit) -> (singular: String, plural: String) {
        switch unit {
        case .stepsPerMinute: ("step per minute", "steps per minute")
        case .percentLegLength: ("percent of leg length", "percent of leg length")
        case .centimeters: ("centimetre", "centimetres")
        case .degrees: ("degree", "degrees")
        case .milliseconds: ("millisecond", "milliseconds")
        case .percent: ("percent", "percent")
        case .metersPerSecond: ("metre per second", "metres per second")
        case .watts: ("watt", "watts")
        case .beatsPerMinute: ("beat per minute", "beats per minute")
        }
    }

    /// True for symbols written against the number: "8°", "42%", "12% leg length".
    public var attachesToNumber: Bool {
        symbol.hasPrefix("°") || symbol.hasPrefix("%")
    }

    /// Number plus symbol for display: "172 spm", "8°".
    public func visible(_ number: String) -> String {
        if symbol.isEmpty { return number }
        return attachesToNumber ? number + symbol : number + " " + symbol
    }

    /// Number plus unit for VoiceOver: "172 steps per minute", "1 degree".
    public func spoken(_ number: String, isSingular: Bool) -> String {
        let name = isSingular ? spokenSingular : spokenPlural
        return name.isEmpty ? number : number + " " + name
    }

    /// Formats and joins in one step for display.
    public func visible(_ value: Double, fractionDigits: Int = 0) -> String {
        visible(DisplayNumber.visible(value, fractionDigits: fractionDigits))
    }

    /// Formats and joins in one step for VoiceOver.
    public func spoken(_ value: Double, fractionDigits: Int = 0) -> String {
        spoken(DisplayNumber.spoken(value, fractionDigits: fractionDigits),
               isSingular: DisplayNumber.isSingular(value, fractionDigits: fractionDigits))
    }
}
