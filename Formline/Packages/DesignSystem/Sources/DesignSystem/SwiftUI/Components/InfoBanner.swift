#if canImport(SwiftUI)
import SwiftUI

/// A notice: the pain banner, a capture hint, an explanation of why something is not shown.
///
/// The kind is shown by the symbol's shape as well as by colour, and VoiceOver reads the kind first
/// ("Important. …"), then the title and the message, as one element.
public struct InfoBanner: View {
    private let kind: BannerKind
    private let title: String?
    private let message: String

    /// - Parameter title: Optional short heading above the message.
    public init(kind: BannerKind = .info, title: String? = nil, message: String) {
        self.kind = kind
        self.title = title
        self.message = message
    }

    /// The banner shown wherever pain data is shown.
    public static var pain: InfoBanner {
        InfoBanner(kind: .caution, message: BannerCopy.pain)
    }

    public var body: some View {
        AdaptiveStack(verticalAlignment: .firstTextBaseline, spacing: Spacing.md) {
            Image(systemName: kind.symbol)
                .font(.formline(.headline))
                .foregroundStyle(kind.foreground)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Spacing.xs) {
                if let title, !title.isEmpty {
                    Text(title)
                        .font(.formline(.headline))
                }
                Text(message)
                    .font(.formline(.callout))
            }
            .foregroundStyle(ColorToken.textPrimary)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(Spacing.md)
        .background(kind.background, in: shape)
        .overlay {
            shape.strokeBorder(kind.foreground, lineWidth: Sizing.outlineWidth)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(BannerCopy.accessibilityLabel(kind: kind, title: title, message: message))
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
    }
}

// Previews need Xcode's macro plugin. Builds without it can pass -DFORMLINE_NO_PREVIEWS.
#if DEBUG && !FORMLINE_NO_PREVIEWS
#Preview("InfoBanner") {
    VStack(spacing: Spacing.lg) {
        InfoBanner.pain
        InfoBanner(title: "Stays on this iPhone",
                   message: "Video is analysed on this iPhone and stays here unless you share it.")
    }
    .padding(Spacing.lg)
    .background(ColorToken.surface)
}

#Preview("InfoBanner, dark at AX5") {
    InfoBanner.pain
        .padding(Spacing.lg)
        .background(ColorToken.surface)
        .dynamicTypeSize(.accessibility5)
        .preferredColorScheme(.dark)
}
#endif
#endif
