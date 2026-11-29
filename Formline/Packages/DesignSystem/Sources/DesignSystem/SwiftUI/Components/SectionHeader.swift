#if canImport(SwiftUI)
import SwiftUI

/// A section title with an optional subtitle and an optional trailing action.
/// The title is marked as a heading so VoiceOver's rotor can jump between sections.
public struct SectionHeader: View {
    private let title: String
    private let subtitle: String?
    private let actionTitle: String?
    private let action: (@MainActor () -> Void)?

    /// A header with no action.
    public init(_ title: String, subtitle: String? = nil) {
        self.title = title
        self.subtitle = subtitle
        actionTitle = nil
        action = nil
    }

    /// A header with a trailing action such as "See all".
    public init(_ title: String, subtitle: String? = nil, actionTitle: String, action: @escaping @MainActor () -> Void) {
        self.title = title
        self.subtitle = subtitle
        self.actionTitle = actionTitle
        self.action = action
    }

    public var body: some View {
        AdaptiveStack(verticalAlignment: .firstTextBaseline, spacing: Spacing.md) {
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(title)
                    .font(.formline(.sectionTitle))
                    .foregroundStyle(ColorToken.textPrimary)
                if let subtitle {
                    Text(subtitle)
                        .font(.formline(.callout))
                        .foregroundStyle(ColorToken.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            if let actionTitle, let action {
                Button(action: action) {
                    Text(actionTitle)
                        .font(.formline(.label))
                        .foregroundStyle(ColorToken.accent)
                        .frame(minWidth: Sizing.minimumTapTarget, minHeight: Sizing.minimumTapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// Previews need Xcode's macro plugin. Builds without it can pass -DFORMLINE_NO_PREVIEWS.
#if DEBUG && !FORMLINE_NO_PREVIEWS
#Preview("SectionHeader") {
    VStack(alignment: .leading, spacing: Spacing.xl) {
        SectionHeader("Your form")
        SectionHeader("History", subtitle: "Side view, treadmill", actionTitle: "See all") {}
    }
    .padding(Spacing.lg)
    .background(ColorToken.surface)
}

#Preview("SectionHeader, AX4") {
    SectionHeader("History", subtitle: "Side view, treadmill", actionTitle: "See all") {}
        .padding(Spacing.lg)
        .background(ColorToken.surface)
        .dynamicTypeSize(.accessibility4)
}
#endif
#endif
