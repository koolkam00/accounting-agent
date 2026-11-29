import Core
import Foundation

/// Treadmill: the belt speed in PIXELS per second that event detection subtracts, "so the foot is ~stationary
/// relative to the belt" (spec §4.6.2).
///
/// Priority: the belt speed the runner entered, converted with the scale. When that is not available (no speed
/// entered, or no scale) the speed read off the planted feet is used. The feet also overrule an entered speed
/// that disagrees with them by more than `beltSpeedDisagreementTolerance` (a typing slip, a mis-calibrated
/// treadmill display, a wrong height): event detection needs the belt speed that is actually in the picture.
struct BeltSpeedResolver: Sendable {
    let disagreementTolerance: Double

    /// - Parameters:
    ///   - entered: belt speed in metres per second.
    ///   - observed: speed of the planted feet in pixels per second (any sign).
    /// - Returns: a positive speed in pixels per second, or `nil` when neither source is usable.
    func pixelsPerSecond(entered: Double?, scale: ScaleEstimate?, observed: Double?) -> Double? {
        let fromFeet = observed.map { abs($0) }.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        var fromEntry: Double?
        if let entered, entered > 0, entered.isFinite, let scale, scale.metersPerPixel > 0 {
            fromEntry = entered / scale.metersPerPixel
        }
        guard let fromEntry else { return fromFeet }
        if let fromFeet, abs(fromEntry - fromFeet) > disagreementTolerance * fromFeet { return fromFeet }
        return fromEntry
    }
}
