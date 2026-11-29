#if canImport(SwiftUI)
import SwiftUI

/// A raised, outlined container. Groups related content and gives VoiceOver a container to move through;
/// the content keeps its own labels and stays individually reachable.
public struct Card<Content: View>: View {
    private let contentPadding: CGFloat
    private let groupLabel: String?
    private let content: Content

    /// - Parameter accessibilityLabel: Optional name for the group, announced when VoiceOver enters the card.
    public init(padding: CGFloat = Spacing.lg, accessibilityLabel: String? = nil, @ViewBuilder content: () -> Content) {
        contentPadding = padding
        groupLabel = accessibilityLabel
        self.content = content()
    }

    public var body: some View {
        let container = content
            .padding(contentPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ColorToken.surfaceRaised, in: shape)
            .overlay {
                shape.strokeBorder(ColorToken.border, lineWidth: Sizing.outlineWidth)
            }
            .accessibilityElement(children: .contain)
        if let groupLabel {
            container.accessibilityLabel(groupLabel)
        } else {
            container
        }
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Radius.lg, style: .continuous)
    }
}

// Previews need Xcode's macro plugin. Builds without it can pass -DFORMLINE_NO_PREVIEWS.
#if DEBUG && !FORMLINE_NO_PREVIEWS
#Preview("Card") {
    VStack(spacing: Spacing.lg) {
        Card(accessibilityLabel: "Cadence") {
            VStack(alignment: .leading, spacing: Spacing.sm) {
                Text("Cadence")
                    .textRole(.headline, color: .textPrimary)
                Text("Typical for runners at your pace.")
                    .textRole(.callout, color: .textSecondary)
            }
        }
    }
    .padding(Spacing.lg)
    .background(ColorToken.surface)
}

#Preview("Card, dark") {
    Card {
        Text("Stays on this iPhone.")
            .textRole(.body, color: .textPrimary)
    }
    .padding(Spacing.lg)
    .background(ColorToken.surface)
    .preferredColorScheme(.dark)
}
#endif
#endif
