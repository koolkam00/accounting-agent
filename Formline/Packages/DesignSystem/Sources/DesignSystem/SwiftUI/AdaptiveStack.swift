#if canImport(SwiftUI)
import SwiftUI

/// A row that becomes a column at accessibility text sizes (AX1–AX5), where side-by-side content
/// would otherwise be squeezed into a few characters per line.
///
/// Do not put a `Spacer` inside: in the column form it would stretch vertically. Give the leading child
/// `.frame(maxWidth: .infinity, alignment: .leading)` instead.
public struct AdaptiveStack<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private let horizontalAlignment: HorizontalAlignment
    private let verticalAlignment: VerticalAlignment
    private let spacing: CGFloat?
    private let content: Content

    /// - Parameters:
    ///   - horizontalAlignment: Alignment of the children when stacked as a column.
    ///   - verticalAlignment: Alignment of the children when laid out as a row.
    public init(horizontalAlignment: HorizontalAlignment = .leading, verticalAlignment: VerticalAlignment = .center,
                spacing: CGFloat? = Spacing.sm, @ViewBuilder content: () -> Content) {
        self.horizontalAlignment = horizontalAlignment
        self.verticalAlignment = verticalAlignment
        self.spacing = spacing
        self.content = content()
    }

    public var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: horizontalAlignment, spacing: spacing))
            : AnyLayout(HStackLayout(alignment: verticalAlignment, spacing: spacing))
        layout {
            content
        }
    }
}

/// A row that becomes a column whenever the row does not fit the available width, at any text size.
/// Used for groups of chips and badges.
public struct FittingStack<Content: View>: View {
    private let horizontalAlignment: HorizontalAlignment
    private let verticalAlignment: VerticalAlignment
    private let spacing: CGFloat?
    private let content: Content

    /// - Parameters:
    ///   - horizontalAlignment: Alignment of the children when stacked as a column.
    ///   - verticalAlignment: Alignment of the children when laid out as a row.
    public init(horizontalAlignment: HorizontalAlignment = .leading, verticalAlignment: VerticalAlignment = .center,
                spacing: CGFloat? = Spacing.sm, @ViewBuilder content: () -> Content) {
        self.horizontalAlignment = horizontalAlignment
        self.verticalAlignment = verticalAlignment
        self.spacing = spacing
        self.content = content()
    }

    public var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: verticalAlignment, spacing: spacing) {
                content
            }
            VStack(alignment: horizontalAlignment, spacing: spacing) {
                content
            }
        }
    }
}
#endif
