import Foundation

/// WCAG 2.2 contrast maths.
public enum Contrast {
    /// SC 1.4.3 (AA) minimum for text. Formline applies it to text of every size, because with Dynamic Type
    /// the "large text" allowance can never be assumed.
    public static let minimumForText = 4.5
    /// SC 1.4.11 (AA) minimum for icons, outlines, and the parts of a graphic needed to read it.
    public static let minimumForNonText = 3.0

    /// WCAG 2.2 relative luminance of a colour: 0 for black, 1 for white.
    public static func relativeLuminance(_ color: SRGBColor) -> Double {
        color.relativeLuminance
    }

    /// Contrast ratio between two colours, from 1 (identical) to 21 (black on white). Order does not matter.
    public static func ratio(_ first: SRGBColor, _ second: SRGBColor) -> Double {
        let a = first.relativeLuminance
        let b = second.relativeLuminance
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    /// Contrast ratio between two tokens in one appearance.
    public static func ratio(_ first: ColorToken, _ second: ColorToken, in variant: PaletteVariant) -> Double {
        ratio(first.value(for: variant), second.value(for: variant))
    }
}
