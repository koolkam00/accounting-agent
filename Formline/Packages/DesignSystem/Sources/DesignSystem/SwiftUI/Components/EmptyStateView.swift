#if canImport(SwiftUI)
import SwiftUI

/// What a screen shows when there is nothing to show yet: a symbol, a title, a sentence and, optionally,
/// the one thing to do next. The symbol is decoration; VoiceOver reads the title and message together.
public struct EmptyStateView: View {
    private let symbol: String
    private let title: String
    private let message: String
    private let actionTitle: String?
    private let action: (@MainActor () -> Void)?

    @ScaledMetric(relativeTo: .title2) private var symbolSize: CGFloat = Sizing.emptyStateIcon

    /// An empty state with nothing to do next.
    public init(symbol: String = IconName.runner, title: String, message: String) {
        self.symbol = symbol
        self.title = title
        self.message = message
        actionTitle = nil
        action = nil
    }

    /// An empty state with the one action that fills it.
    public init(symbol: String = IconName.runner, title: String, message: String,
                actionTitle: String, action: @escaping @MainActor () -> Void) {
        self.symbol = symbol
        self.title = title
        self.message = message
        self.actionTitle = actionTitle
        self.action = action
    }

    public var body: some View {
        VStack(spacing: Spacing.lg) {
            VStack(spacing: Spacing.sm) {
                Image(systemName: symbol)
                    .font(.formline(.display))
                    .foregroundStyle(ColorToken.textSecondary)
                    .frame(minWidth: symbolSize, minHeight: symbolSize)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.formline(.title))
                    .foregroundStyle(ColorToken.textPrimary)
                Text(message)
                    .font(.formline(.body))
                    .foregroundStyle(ColorToken.textSecondary)
            }
            .multilineTextAlignment(.center)
            .accessibilityElement(children: .combine)

            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(PrimaryButtonStyle())
            }
        }
        .padding(Spacing.xl)
        .frame(maxWidth: .infinity)
    }
}

// Previews need Xcode's macro plugin. Builds without it can pass -DFORMLINE_NO_PREVIEWS.
#if DEBUG && !FORMLINE_NO_PREVIEWS
#Preview("EmptyStateView") {
    EmptyStateView(title: "No runs filmed yet",
                   message: "Film about ten seconds of running from the side to see how you move.",
                   actionTitle: "Film a run") {}
        .background(ColorToken.surface)
}

#Preview("EmptyStateView, dark at AX5") {
    EmptyStateView(symbol: IconName.watch, title: "No Watch runs yet",
                   message: "Runs recorded with Apple Watch appear here.")
        .background(ColorToken.surface)
        .dynamicTypeSize(.accessibility5)
        .preferredColorScheme(.dark)
}
#endif
#endif
