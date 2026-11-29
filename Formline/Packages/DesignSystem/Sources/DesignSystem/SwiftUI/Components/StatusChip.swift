#if canImport(SwiftUI)
import Core
import SwiftUI

/// Where a value sits relative to its band: "Typical for your pace", "Worth watching",
/// "Outside the usual range" or "Not measured", each with its own symbol.
///
/// Callers decide whether a chip belongs at all: low-confidence values never get one (§4.1).
/// `MetricRow` applies that rule for you.
public struct StatusChip: View {
    private let style: StatusStyle
    private let isCompact: Bool

    /// - Parameters:
    ///   - source: Whose band the status was judged against; `.personal` changes the wording to "Typical for you".
    ///   - isCompact: Shows the one-word form ("Typical"). VoiceOver still reads the full phrase.
    public init(_ status: BandStatus, source: BandSource = .population, isCompact: Bool = false) {
        style = .band(status, source: source)
        self.isCompact = isCompact
    }

    public var body: some View {
        StatusBadge(style, isCompact: isCompact)
            .accessibilityLabel(style.accessibilityLabel)
    }
}

// Previews need Xcode's macro plugin. Builds without it can pass -DFORMLINE_NO_PREVIEWS.
#if DEBUG && !FORMLINE_NO_PREVIEWS
#Preview("StatusChip") {
    VStack(alignment: .leading, spacing: Spacing.sm) {
        ForEach(BandStatus.allCases, id: \.self) { status in
            StatusChip(status)
        }
        StatusChip(.typical, source: .personal)
        StatusChip(.watch, isCompact: true)
    }
    .padding(Spacing.lg)
    .background(ColorToken.surface)
}

#Preview("StatusChip, dark at AX5") {
    VStack(alignment: .leading, spacing: Spacing.sm) {
        ForEach(BandStatus.allCases, id: \.self) { status in
            StatusChip(status)
        }
    }
    .padding(Spacing.lg)
    .background(ColorToken.surface)
    .dynamicTypeSize(.accessibility5)
    .preferredColorScheme(.dark)
}
#endif
#endif
