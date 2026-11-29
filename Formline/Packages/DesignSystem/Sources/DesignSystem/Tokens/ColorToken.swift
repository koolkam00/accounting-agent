import Foundation

/// The Formline palette. Every colour a component draws comes from one of these tokens.
///
/// The look is calm and sporty: ink-navy text, one cobalt accent, and status hues (teal, indigo, plum, slate)
/// chosen so that a results screen never reads as a red/amber/green dashboard. Colour is always redundant:
/// each status also has a text label and an SF Symbol (`StatusStyle`).
///
/// Status tokens come in pairs: `x` is the content colour (label, icon, outline) and `xBackground` is the
/// tinted container it sits on. Content colours are also legible directly on `surface` and `surfaceRaised`.
public enum ColorToken: String, Sendable, CaseIterable, Hashable {
    // MARK: Surfaces and text
    /// Screen background.
    case surface
    /// Cards and other raised containers.
    case surfaceRaised
    case textPrimary
    case textSecondary

    // MARK: Accent
    /// Primary actions, links, progress.
    case accent
    /// Primary button while pressed.
    case accentPressed
    /// Tinted fill behind accent-coloured content (secondary button while pressed).
    case accentSubtle
    /// Content on top of `accent` / `accentPressed`.
    case onAccent
    /// Outlines that carry meaning: card edges, control boundaries, gauge tracks. At least 3:1 on both surfaces.
    case border

    // MARK: Band status (§4.1)
    case bandTypical
    case bandTypicalBackground
    case bandWatch
    case bandWatchBackground
    case bandOutside
    case bandOutsideBackground
    case bandNotMeasured
    case bandNotMeasuredBackground

    // MARK: Confidence tier (§4.7)
    case confidenceHigh
    case confidenceHighBackground
    case confidenceMedium
    case confidenceMediumBackground
    case confidenceLow
    case confidenceLowBackground
    case confidenceNotReported
    case confidenceNotReportedBackground

    // MARK: Comparison verdict (§4.7)
    case verdictRealChange
    case verdictRealChangeBackground
    case verdictWithinNoise
    case verdictWithinNoiseBackground
    case verdictNotComparable
    case verdictNotComparableBackground

    // MARK: Evidence grade (§4.1)
    case evidenceA
    case evidenceABackground
    case evidenceB
    case evidenceBBackground
    case evidenceC
    case evidenceCBackground

    // MARK: Banners
    case info
    case infoBackground
    case caution
    case cautionBackground

    /// The token's colour in one appearance.
    public func value(for variant: PaletteVariant) -> SRGBColor {
        switch variant {
        case .light: light
        case .dark: dark
        }
    }

    /// Value in the light appearance.
    public var light: SRGBColor { SRGBColor(hex: hexPair.light) }
    /// Value in the dark appearance.
    public var dark: SRGBColor { SRGBColor(hex: hexPair.dark) }
}
