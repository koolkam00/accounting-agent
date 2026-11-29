#if canImport(SwiftUI)
import Core
import SwiftUI

/// The confidence tier every metric value carries (§4.7): "High confidence", "Medium confidence",
/// "Low confidence" or "Not reported". The symbol is a circle that is full, half full, dotted or struck through.
public struct ConfidenceBadge: View {
    private let style: StatusStyle
    private let isCompact: Bool

    /// - Parameter isCompact: Shows the one-word form ("High"). VoiceOver still reads the full phrase.
    public init(_ tier: ConfidenceTier, isCompact: Bool = false) {
        style = .confidence(tier)
        self.isCompact = isCompact
    }

    public var body: some View {
        StatusBadge(style, isCompact: isCompact)
            .accessibilityLabel(style.accessibilityLabel)
    }
}

// Previews need Xcode's macro plugin. Builds without it can pass -DFORMLINE_NO_PREVIEWS.
#if DEBUG && !FORMLINE_NO_PREVIEWS
#Preview("ConfidenceBadge") {
    VStack(alignment: .leading, spacing: Spacing.sm) {
        ForEach(ConfidenceTier.allCases, id: \.self) { tier in
            ConfidenceBadge(tier)
        }
        ConfidenceBadge(.high, isCompact: true)
    }
    .padding(Spacing.lg)
    .background(ColorToken.surface)
}

#Preview("ConfidenceBadge, dark") {
    VStack(alignment: .leading, spacing: Spacing.sm) {
        ForEach(ConfidenceTier.allCases, id: \.self) { tier in
            ConfidenceBadge(tier)
        }
    }
    .padding(Spacing.lg)
    .background(ColorToken.surface)
    .preferredColorScheme(.dark)
}
#endif
#endif
