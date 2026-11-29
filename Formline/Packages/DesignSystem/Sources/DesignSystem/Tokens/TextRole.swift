import Foundation

/// The Dynamic Type text styles. Mirrors `Font.TextStyle` so typography can be described, and tested,
/// without SwiftUI.
public enum DynamicTypeStyle: String, Sendable, CaseIterable, Hashable {
    case largeTitle
    case title
    case title2
    case title3
    case headline
    case body
    case callout
    case subheadline
    case footnote
    case caption
    case caption2
}

/// The font weights the design system uses.
public enum FontWeightToken: String, Sendable, CaseIterable, Hashable {
    case regular
    case medium
    case semibold
    case bold
}

/// What a piece of text is for. Every role resolves to a Dynamic Type text style, never to a point size,
/// so all text follows the reader's text-size setting up to AX5.
public enum TextRole: String, Sendable, CaseIterable, Hashable {
    /// Screen titles.
    case display
    /// Card and sheet titles.
    case title
    /// Section headers.
    case sectionTitle
    /// Row titles, Focus headline.
    case headline
    case body
    case bodyEmphasis
    /// Supporting copy.
    case callout
    /// The number in a metric row.
    case metricValue
    /// The unit after the number.
    case metricUnit
    /// Chip, badge and button labels.
    case label
    /// Captions, intervals, band descriptions.
    case caption
    /// Small heading above a card title, e.g. "Your Focus".
    case eyebrow

    /// The Dynamic Type text style the role is set in.
    public var textStyle: DynamicTypeStyle {
        switch self {
        case .display: .largeTitle
        case .title: .title2
        case .sectionTitle: .title3
        case .headline: .headline
        case .body, .bodyEmphasis: .body
        case .callout: .callout
        case .metricValue: .title2
        case .metricUnit: .subheadline
        case .label: .subheadline
        case .caption: .footnote
        case .eyebrow: .footnote
        }
    }

    /// The role's font weight.
    public var weight: FontWeightToken {
        switch self {
        case .display: .bold
        case .title, .sectionTitle, .headline, .bodyEmphasis, .metricValue, .eyebrow: .semibold
        case .label: .medium
        case .body, .callout, .metricUnit, .caption: .regular
        }
    }

    /// Rounded letterforms give titles and numbers the sporty note; running text stays in the default design.
    public var usesRoundedDesign: Bool {
        switch self {
        case .display, .title, .metricValue: true
        default: false
        }
    }

    /// Fixed-width digits stop numbers jittering when values update.
    public var usesMonospacedDigits: Bool {
        self == .metricValue
    }
}
