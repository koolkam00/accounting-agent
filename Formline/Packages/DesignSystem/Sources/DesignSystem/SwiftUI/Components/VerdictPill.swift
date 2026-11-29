#if canImport(SwiftUI)
import Core
import SwiftUI

/// The verdict of a comparison between two sessions (§4.7): "Real change", "Within noise" or "Not comparable".
///
/// A comparison with no verdict (a value missing or low-confidence in either session) shows no pill at all;
/// that is the caller's `nil`, not a fourth style.
public struct VerdictPill: View {
    private let style: StatusStyle

    /// A pill for a verdict that exists; show nothing when there is none.
    public init(_ verdict: ComparisonVerdict) {
        style = .verdict(verdict)
    }

    public var body: some View {
        StatusBadge(style)
            .accessibilityLabel(style.accessibilityLabel)
    }
}

// Previews need Xcode's macro plugin. Builds without it can pass -DFORMLINE_NO_PREVIEWS.
#if DEBUG && !FORMLINE_NO_PREVIEWS
#Preview("VerdictPill") {
    VStack(alignment: .leading, spacing: Spacing.sm) {
        ForEach(ComparisonVerdict.allCases, id: \.self) { verdict in
            VerdictPill(verdict)
        }
    }
    .padding(Spacing.lg)
    .background(ColorToken.surface)
}

#Preview("VerdictPill, dark at AX3") {
    VStack(alignment: .leading, spacing: Spacing.sm) {
        ForEach(ComparisonVerdict.allCases, id: \.self) { verdict in
            VerdictPill(verdict)
        }
    }
    .padding(Spacing.lg)
    .background(ColorToken.surface)
    .dynamicTypeSize(.accessibility3)
    .preferredColorScheme(.dark)
}
#endif
#endif
