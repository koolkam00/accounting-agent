#if canImport(SwiftUI)
import Core
import SwiftUI

/// The evidence grade behind a band (§4.1): A, B or C. The letter appears in the label and in the symbol,
/// and VoiceOver also reads what the grade means.
///
/// A band with two grades ("B/C") shows one badge per grade.
public struct EvidenceGradeBadge: View {
    private let style: StatusStyle
    private let isCompact: Bool

    /// - Parameter isCompact: Shows "Grade A" instead of "Grade A evidence".
    public init(_ grade: EvidenceGrade, isCompact: Bool = false) {
        style = .evidence(grade)
        self.isCompact = isCompact
    }

    public var body: some View {
        StatusBadge(style, isCompact: isCompact)
            .accessibilityLabel(style.accessibilityLabel)
    }
}

// Previews need Xcode's macro plugin. Builds without it can pass -DFORMLINE_NO_PREVIEWS.
#if DEBUG && !FORMLINE_NO_PREVIEWS
#Preview("EvidenceGradeBadge") {
    VStack(alignment: .leading, spacing: Spacing.sm) {
        ForEach(EvidenceGrade.allCases, id: \.self) { grade in
            EvidenceGradeBadge(grade)
        }
        FittingStack {
            EvidenceGradeBadge(.b, isCompact: true)
            EvidenceGradeBadge(.c, isCompact: true)
        }
    }
    .padding(Spacing.lg)
    .background(ColorToken.surface)
}

#Preview("EvidenceGradeBadge, dark") {
    VStack(alignment: .leading, spacing: Spacing.sm) {
        ForEach(EvidenceGrade.allCases, id: \.self) { grade in
            EvidenceGradeBadge(grade)
        }
    }
    .padding(Spacing.lg)
    .background(ColorToken.surface)
    .preferredColorScheme(.dark)
}
#endif
#endif
