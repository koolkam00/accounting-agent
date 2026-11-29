import Core
import Foundation

/// Spec §4.2 S11: "overground: hipMid travel ÷ time (scaled); treadmill: entered belt speed".
struct SpeedEstimator: Sendable {
    struct Result: Sendable, Equatable {
        var metersPerSecond: Double?
        var source: SpeedSource?
    }

    /// - Parameters:
    ///   - hipSpeedsPixelsPerSecond: one robust hip speed per pass (absolute value). Outdoor only.
    func estimate(environment: CaptureEnvironment, enteredBeltSpeed: Double?, hipSpeedsPixelsPerSecond: [Double],
                  scale: ScaleEstimate?) -> Result {
        switch environment {
        case .treadmill:
            // Never estimated from the picture: without an entered speed there is no speed.
            guard let enteredBeltSpeed, enteredBeltSpeed > 0, enteredBeltSpeed.isFinite else { return Result(metersPerSecond: nil, source: nil) }
            return Result(metersPerSecond: enteredBeltSpeed, source: .treadmillEntered)
        case .outdoor:
            guard let scale, let pixelsPerSecond = Stats.median(hipSpeedsPixelsPerSecond), pixelsPerSecond > 0 else {
                return Result(metersPerSecond: nil, source: nil)
            }
            return Result(metersPerSecond: pixelsPerSecond * scale.metersPerPixel, source: .overgroundTracked)
        }
    }
}
