#if canImport(SwiftUI)
import SwiftUI

/// The one main action on a screen: filled with the accent colour.
/// The tap target is never smaller than 44 × 44 pt and grows with the label at large text sizes.
public struct PrimaryButtonStyle: ButtonStyle {
    private let fillsWidth: Bool

    /// - Parameter fillsWidth: Stretches the button across the available width (the default for a main action).
    public init(fillsWidth: Bool = true) {
        self.fillsWidth = fillsWidth
    }

    public func makeBody(configuration: Configuration) -> some View {
        FormlineButtonBody(configuration: configuration, isPrimary: true, fillsWidth: fillsWidth)
    }
}

/// A supporting action: accent-coloured label inside an accent outline.
/// The tap target is never smaller than 44 × 44 pt.
public struct SecondaryButtonStyle: ButtonStyle {
    private let fillsWidth: Bool

    /// - Parameter fillsWidth: Stretches the button across the available width.
    public init(fillsWidth: Bool = false) {
        self.fillsWidth = fillsWidth
    }

    public func makeBody(configuration: Configuration) -> some View {
        FormlineButtonBody(configuration: configuration, isPrimary: false, fillsWidth: fillsWidth)
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    /// `.buttonStyle(.formlinePrimary)`
    public static var formlinePrimary: PrimaryButtonStyle { PrimaryButtonStyle() }
}

extension ButtonStyle where Self == SecondaryButtonStyle {
    /// `.buttonStyle(.formlineSecondary)`
    public static var formlineSecondary: SecondaryButtonStyle { SecondaryButtonStyle() }
}

/// Shared drawing for both styles. A view of its own so it can read `isEnabled` from the environment.
private struct FormlineButtonBody: View {
    @Environment(\.isEnabled) private var isEnabled

    private let configuration: ButtonStyleConfiguration
    private let isPrimary: Bool
    private let fillsWidth: Bool

    init(configuration: ButtonStyleConfiguration, isPrimary: Bool, fillsWidth: Bool) {
        self.configuration = configuration
        self.isPrimary = isPrimary
        self.fillsWidth = fillsWidth
    }

    var body: some View {
        configuration.label
            .font(.formline(.headline))
            .multilineTextAlignment(.center)
            .foregroundStyle(isPrimary ? ColorToken.onAccent : ColorToken.accent)
            .padding(.horizontal, Spacing.lg)
            .padding(.vertical, Spacing.md)
            .frame(minWidth: Sizing.minimumTapTarget, maxWidth: fillsWidth ? .infinity : nil,
                   minHeight: Sizing.minimumTapTarget)
            .background(fill, in: shape)
            .overlay {
                if !isPrimary {
                    shape.strokeBorder(ColorToken.accent, lineWidth: Sizing.strongOutlineWidth)
                }
            }
            .contentShape(shape)
            // Disabled controls are exempt from the contrast minimum (WCAG 2.2 SC 1.4.3); they stay legible.
            .opacity(isEnabled ? 1 : 0.5)
            .accessibilityAddTraits(.isButton)
    }

    /// Pressed state is a colour change, not a movement, so there is nothing for Reduce Motion to switch off.
    private var fill: ColorToken {
        if isPrimary {
            return configuration.isPressed ? .accentPressed : .accent
        }
        return configuration.isPressed ? .accentSubtle : .surfaceRaised
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
    }
}

// Previews need Xcode's macro plugin. Builds without it can pass -DFORMLINE_NO_PREVIEWS.
#if DEBUG && !FORMLINE_NO_PREVIEWS
#Preview("Button styles") {
    VStack(spacing: Spacing.lg) {
        Button("Film a run") {}
            .buttonStyle(.formlinePrimary)
        Button("Import a clip") {}
            .buttonStyle(.formlineSecondary)
        Button("Film a run") {}
            .buttonStyle(PrimaryButtonStyle())
            .disabled(true)
        Button("OK") {}
            .buttonStyle(PrimaryButtonStyle(fillsWidth: false))
    }
    .padding(Spacing.lg)
    .background(ColorToken.surface)
}

#Preview("Button styles, dark at AX5") {
    VStack(spacing: Spacing.lg) {
        Button("Film a run") {}
            .buttonStyle(.formlinePrimary)
        Button("Import a clip") {}
            .buttonStyle(.formlineSecondary)
    }
    .padding(Spacing.lg)
    .background(ColorToken.surface)
    .dynamicTypeSize(.accessibility5)
    .preferredColorScheme(.dark)
}
#endif
#endif
