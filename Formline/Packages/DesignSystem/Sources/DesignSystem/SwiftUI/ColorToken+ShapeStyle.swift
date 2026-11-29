#if canImport(SwiftUI)
import SwiftUI

extension PaletteVariant {
    /// The palette variant for a SwiftUI colour scheme.
    public init(_ colorScheme: ColorScheme) {
        self = colorScheme == .dark ? .dark : .light
    }
}

extension SRGBColor {
    /// The colour as a concrete SwiftUI value. Does not adapt to light/dark.
    public var resolvedColor: Color.Resolved {
        Color.Resolved(colorSpace: .sRGB, red: Float(red), green: Float(green), blue: Float(blue), opacity: 1)
    }
}

/// Tokens are shape styles, so they go wherever SwiftUI takes one:
/// `.foregroundStyle(ColorToken.textPrimary)`, `.fill(ColorToken.accent)`, `.background(ColorToken.surface)`.
/// The light or dark value is picked from the environment's colour scheme when the view is drawn,
/// so tokens follow the system appearance and any `preferredColorScheme` override on every platform.
extension ColorToken: ShapeStyle {
    public func resolve(in environment: EnvironmentValues) -> Color.Resolved {
        value(for: PaletteVariant(environment.colorScheme)).resolvedColor
    }
}

extension Color {
    /// A light/dark adaptive `Color` for a token, for APIs that need a `Color` rather than any `ShapeStyle`.
    public init(token: ColorToken) {
        self.init(token)
    }
}

extension ShapeStyle where Self == ColorToken {
    /// Leading-dot spelling: `.foregroundStyle(.token(.textSecondary))`.
    public static func token(_ token: ColorToken) -> ColorToken { token }
}
#endif
