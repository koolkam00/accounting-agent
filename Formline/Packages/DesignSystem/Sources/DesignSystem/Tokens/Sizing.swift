import Foundation

/// Fixed sizes that are not spacing. Anything that should grow with Dynamic Type is scaled in the view
/// (`@ScaledMetric`); these are the base values at the default text size.
public enum Sizing {
    /// Minimum width and height of anything tappable (Apple HIG; exceeds WCAG 2.2 SC 2.5.8's 24 pt).
    public static let minimumTapTarget: CGFloat = 44
    /// Outline width for cards, chips, secondary buttons and gauge tracks.
    public static let outlineWidth: CGFloat = 1
    /// Emphasised outline (secondary button).
    public static let strongOutlineWidth: CGFloat = 1.5
    /// Base height of the band gauge's range bar.
    public static let gaugeTrackHeight: CGFloat = 14
    /// Base width of the band gauge's value marker.
    public static let gaugeMarkerWidth: CGFloat = 4
    /// How far the value marker's halo extends past the marker on each side.
    public static let gaugeMarkerHalo: CGFloat = 2
    /// Base height of a linear progress bar.
    public static let progressBarHeight: CGFloat = 8
    /// Base size of the icon in an empty state.
    public static let emptyStateIcon: CGFloat = 44
}
