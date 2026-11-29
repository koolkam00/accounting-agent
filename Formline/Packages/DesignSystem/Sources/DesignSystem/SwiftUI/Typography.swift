#if canImport(SwiftUI)
import SwiftUI

extension DynamicTypeStyle {
    /// The matching SwiftUI text style.
    public var fontTextStyle: Font.TextStyle {
        switch self {
        case .largeTitle: .largeTitle
        case .title: .title
        case .title2: .title2
        case .title3: .title3
        case .headline: .headline
        case .body: .body
        case .callout: .callout
        case .subheadline: .subheadline
        case .footnote: .footnote
        case .caption: .caption
        case .caption2: .caption2
        }
    }
}

extension FontWeightToken {
    /// The matching SwiftUI font weight.
    public var fontWeight: Font.Weight {
        switch self {
        case .regular: .regular
        case .medium: .medium
        case .semibold: .semibold
        case .bold: .bold
        }
    }
}

extension Font {
    /// The font for a text role. Always a Dynamic Type text style, so it scales with the reader's
    /// text-size setting all the way to AX5; there are no fixed point sizes in the design system.
    public static func formline(_ role: TextRole) -> Font {
        let font = Font.system(role.textStyle.fontTextStyle,
                               design: role.usesRoundedDesign ? .rounded : .default,
                               weight: role.weight.fontWeight)
        return role.usesMonospacedDigits ? font.monospacedDigit() : font
    }
}

extension View {
    /// Applies a text role's font.
    public func textRole(_ role: TextRole) -> some View {
        font(.formline(role))
    }

    /// Applies a text role's font and a token colour.
    public func textRole(_ role: TextRole, color: ColorToken) -> some View {
        font(.formline(role)).foregroundStyle(color)
    }
}
#endif
