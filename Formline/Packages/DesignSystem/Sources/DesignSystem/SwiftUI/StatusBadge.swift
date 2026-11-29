#if canImport(SwiftUI)
import SwiftUI

/// Symbol and label on a tinted, outlined pill. The shared drawing for `StatusChip`, `ConfidenceBadge`,
/// `VerdictPill` and `EvidenceGradeBadge`.
///
/// The meaning is in the words and in the symbol's shape; the colour only reinforces it. VoiceOver reads
/// the style's own `accessibilityLabel` as one element.
struct StatusBadge: View {
    private let style: StatusStyle
    private let isCompact: Bool

    // Padding and corner radius grow with the label's text style, so a one-line badge stays a pill at every
    // text size and a wrapped label is never clipped by the corners.
    @ScaledMetric(relativeTo: .subheadline) private var horizontalPadding: CGFloat = Spacing.md
    @ScaledMetric(relativeTo: .subheadline) private var verticalPadding: CGFloat = Spacing.xs
    @ScaledMetric(relativeTo: .subheadline) private var cornerRadius: CGFloat = 14

    init(_ style: StatusStyle, isCompact: Bool = false) {
        self.style = style
        self.isCompact = isCompact
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.xs) {
            Image(systemName: style.symbol)
                .accessibilityHidden(true)
            Text(isCompact ? style.shortLabel : style.label)
                .multilineTextAlignment(.leading)
        }
        .font(.formline(.label))
        .foregroundStyle(style.foreground)
        .padding(.horizontal, horizontalPadding)
        .padding(.vertical, verticalPadding)
        .background(style.background, in: shape)
        .overlay {
            shape.strokeBorder(style.foreground, lineWidth: Sizing.outlineWidth)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(style.accessibilityLabel)
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    }
}
#endif
