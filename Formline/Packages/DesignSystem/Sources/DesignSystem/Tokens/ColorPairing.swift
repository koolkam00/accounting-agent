import Foundation

/// One foreground/background combination a component draws, and what it is used for.
/// `ColorPairing.all` is the full declared list; `ContrastTests` checks every entry in light and dark.
public struct ColorPairing: Sendable, Hashable, CustomStringConvertible {
    /// What the foreground is, which decides the contrast it must reach.
    public enum Usage: String, Sendable, CaseIterable, Hashable {
        /// Text of any size (WCAG 2.2 SC 1.4.3, AA).
        case text
        /// Icons, outlines, control boundaries and the parts of a gauge needed to read it (SC 1.4.11, AA).
        case nonText

        /// The WCAG 2.2 AA minimum for this usage.
        public var minimumRatio: Double {
            switch self {
            case .text: Contrast.minimumForText
            case .nonText: Contrast.minimumForNonText
            }
        }
    }

    public let foreground: ColorToken
    public let background: ColorToken
    public let usage: Usage
    /// Where the pairing is drawn, e.g. "BandGauge: value marker".
    public let component: String

    /// Reads as a sentence: `ColorPairing(.onAccent, on: .accent, .text, component: "…")`.
    public init(_ foreground: ColorToken, on background: ColorToken, _ usage: Usage, component: String) {
        self.foreground = foreground
        self.background = background
        self.usage = usage
        self.component = component
    }

    /// Contrast ratio of the pairing in one appearance.
    public func ratio(in variant: PaletteVariant) -> Double {
        Contrast.ratio(foreground, background, in: variant)
    }

    /// True when the ratio reaches the minimum for the pairing's usage.
    public func passes(in variant: PaletteVariant) -> Bool {
        ratio(in: variant) >= usage.minimumRatio
    }

    public var description: String {
        "\(foreground.rawValue) on \(background.rawValue) [\(usage.rawValue)] – \(component)"
    }
}
