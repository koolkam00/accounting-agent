import Foundation

/// Corner radii in points. Chips and buttons that should be fully rounded use a `Capsule` instead.
public enum Radius {
    /// Small inline elements.
    public static let sm: CGFloat = 6
    /// Buttons, banners.
    public static let md: CGFloat = 10
    /// Cards.
    public static let lg: CGFloat = 16

    /// The scale, smallest first.
    public static let scale: [CGFloat] = [sm, md, lg]
}
