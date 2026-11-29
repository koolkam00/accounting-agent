import Core
import Foundation

/// What is applied to a curve on top of the 1-€-smoothed keypoints.
enum CurveSmoothing: Sendable, Equatable {
    /// Nothing more.
    case none
    /// The zero-phase Butterworth low-pass of `AngleFilter`: for quantities measured OVER a stretch of the curve
    /// (a maximum, a mean, a range).
    case lowPass
    /// The small Savitzky–Golay window of `EventWindow`: for quantities read AT an event.
    case eventWindow
}
