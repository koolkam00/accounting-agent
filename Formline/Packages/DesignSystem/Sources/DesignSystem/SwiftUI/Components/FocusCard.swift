#if canImport(SwiftUI)
import Core
import SwiftUI

/// One of a session's one or two priorities (§4.8): what to work on, where it sits, and why, with an
/// optional single action. The card shows no ranking number and there is no way to pass one in.
///
/// VoiceOver reads the text as one element ("Your Focus: Foot landing distance", then the status,
/// confidence and message); the action stays a separate button.
public struct FocusCard: View {
    private let model: FocusCardModel
    private let actionTitle: String?
    private let action: (@MainActor () -> Void)?

    /// A card with no action.
    public init(_ model: FocusCardModel) {
        self.model = model
        actionTitle = nil
        action = nil
    }

    /// A card with one action, e.g. "See drills".
    public init(_ model: FocusCardModel, actionTitle: String, action: @escaping @MainActor () -> Void) {
        self.model = model
        self.actionTitle = actionTitle
        self.action = action
    }

    public var body: some View {
        Card {
            VStack(alignment: .leading, spacing: Spacing.lg) {
                VStack(alignment: .leading, spacing: Spacing.sm) {
                    HStack(alignment: .firstTextBaseline, spacing: Spacing.xs) {
                        Image(systemName: IconName.focus)
                        Text(model.eyebrow)
                    }
                    .font(.formline(.eyebrow))
                    .foregroundStyle(ColorToken.accent)

                    Text(model.title)
                        .font(.formline(.title))
                        .foregroundStyle(ColorToken.textPrimary)

                    // No empty row (and no doubled spacing) when there is neither a chip nor a badge.
                    if model.hasBadges {
                        FittingStack {
                            if let statusStyle = model.statusStyle {
                                StatusBadge(statusStyle)
                            }
                            if let confidence = model.confidence {
                                ConfidenceBadge(confidence)
                            }
                        }
                    }

                    Text(model.message)
                        .font(.formline(.body))
                        .foregroundStyle(ColorToken.textPrimary)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(model.accessibilityLabel)
                .accessibilityValue(model.accessibilityValue)

                if let actionTitle, let action {
                    Button(actionTitle, action: action)
                        .buttonStyle(PrimaryButtonStyle())
                }
            }
        }
    }
}

// Previews need Xcode's macro plugin. Builds without it can pass -DFORMLINE_NO_PREVIEWS.
#if DEBUG && !FORMLINE_NO_PREVIEWS
#Preview("FocusCard") {
    FocusCard(FocusCardModel(title: "Foot landing distance",
                             message: "Your foot lands further ahead of your hips than is typical for runners at your pace.",
                             status: .outside, confidence: .medium),
              actionTitle: "See drills") {}
        .padding(Spacing.lg)
        .background(ColorToken.surface)
}

#Preview("FocusCard, dark at AX5") {
    FocusCard(FocusCardModel(title: "Cadence", message: "A little lower than is typical for runners at your pace.",
                             status: .watch, confidence: .high))
        .padding(Spacing.lg)
        .background(ColorToken.surface)
        .dynamicTypeSize(.accessibility5)
        .preferredColorScheme(.dark)
}
#endif
#endif
