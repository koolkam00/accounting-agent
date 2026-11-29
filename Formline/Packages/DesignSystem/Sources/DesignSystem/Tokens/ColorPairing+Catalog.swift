import Core
import Foundation

extension ColorPairing {
    /// A component can sit on the screen background or inside a card, so anything drawn straight onto
    /// "the surface" has to work on both.
    public static let surfaces: [ColorToken] = [.surface, .surfaceRaised]

    /// Every foreground/background pairing the components use. When a component starts drawing a new
    /// combination, declare it here first; `ContrastTests` then holds it to WCAG 2.2 AA in light and dark.
    public static let all: [ColorPairing] =
        textPairings + buttonPairings + containerPairings + statusPairings + bannerPairings
        + gaugePairings + progressPairings

    private static func onSurfaces(_ foreground: ColorToken, _ usage: Usage, component: String) -> [ColorPairing] {
        surfaces.map { ColorPairing(foreground, on: $0, usage, component: component) }
    }

    /// MetricRow, SectionHeader, EmptyStateView, FocusCard, IntervalText and plain text.
    private static let textPairings: [ColorPairing] =
        onSurfaces(.textPrimary, .text, component: "Text: titles, names, values, messages")
        + onSurfaces(.textSecondary, .text, component: "Text: units, captions, subtitles, IntervalText")
        + onSurfaces(.accent, .text, component: "Text: FocusCard eyebrow, SectionHeader action")
        + onSurfaces(.accent, .nonText, component: "FocusCard: eyebrow symbol")
        + onSurfaces(.textSecondary, .nonText, component: "EmptyStateView: symbol")

    private static let buttonPairings: [ColorPairing] =
        [
            ColorPairing(.onAccent, on: .accent, .text, component: "PrimaryButtonStyle: label"),
            ColorPairing(.onAccent, on: .accentPressed, .text, component: "PrimaryButtonStyle: label, pressed"),
            ColorPairing(.accent, on: .accentSubtle, .text, component: "SecondaryButtonStyle: label, pressed"),
        ]
        + onSurfaces(.accent, .nonText, component: "PrimaryButtonStyle: shape")
        + onSurfaces(.accentPressed, .nonText, component: "PrimaryButtonStyle: shape, pressed")
        + onSurfaces(.accent, .text, component: "SecondaryButtonStyle: label")
        + onSurfaces(.accent, .nonText, component: "SecondaryButtonStyle: outline")

    private static let containerPairings: [ColorPairing] =
        onSurfaces(.border, .nonText, component: "Card: outline")

    /// StatusChip, ConfidenceBadge, VerdictPill and EvidenceGradeBadge, for every case.
    private static let statusPairings: [ColorPairing] =
        pairings(for: BandStatus.allCases.map { StatusStyle.band($0) }, component: "StatusChip")
        + pairings(for: ConfidenceTier.allCases.map { StatusStyle.confidence($0) }, component: "ConfidenceBadge")
        + pairings(for: ComparisonVerdict.allCases.map { StatusStyle.verdict($0) }, component: "VerdictPill")
        + pairings(for: EvidenceGrade.allCases.map { StatusStyle.evidence($0) }, component: "EvidenceGradeBadge")

    private static func pairings(for styles: [StatusStyle], component: String) -> [ColorPairing] {
        styles.flatMap { style in
            [
                ColorPairing(style.foreground, on: style.background, .text, component: "\(component): label"),
                ColorPairing(style.foreground, on: style.background, .nonText, component: "\(component): symbol"),
            ]
            + onSurfaces(style.foreground, .nonText, component: "\(component): outline")
        }
    }

    private static let bannerPairings: [ColorPairing] =
        BannerKind.allCases.flatMap { kind in
            [
                ColorPairing(.textPrimary, on: kind.background, .text, component: "InfoBanner: title and message"),
                ColorPairing(kind.foreground, on: kind.background, .nonText, component: "InfoBanner: symbol"),
            ]
            + onSurfaces(kind.foreground, .nonText, component: "InfoBanner: outline")
        }

    /// The gauge's bar is filled with `surfaceRaised` and outlined, so its parts are judged against that fill
    /// as well as against whatever the gauge sits on.
    private static let gaugePairings: [ColorPairing] =
        onSurfaces(.border, .nonText, component: "BandGauge: bar outline")
        + onSurfaces(.bandTypical, .nonText, component: "BandGauge: band segment")
        + onSurfaces(.textPrimary, .nonText, component: "BandGauge: value marker")
        + [ColorPairing(.surfaceRaised, on: .bandTypical, .nonText, component: "BandGauge: marker halo over the band")]
        + onSurfaces(.textSecondary, .nonText, component: "BandGauge: secondary band bracket")

    private static let progressPairings: [ColorPairing] =
        onSurfaces(.accent, .nonText, component: "StageProgressView: bar fill, done and current symbols")
        + onSurfaces(.border, .nonText, component: "StageProgressView: bar outline, upcoming symbol")
}
