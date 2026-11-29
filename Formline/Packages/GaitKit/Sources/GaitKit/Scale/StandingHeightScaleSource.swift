import Core
import Foundation

/// Spec §4.1 priority 2: "User height vs standing pixel height from the calibration step. Pixel height =
/// ankle→nose distance + a head offset of 0.06 × height. Correct with the leg-length ratio."
///
/// The head offset is 0.06 of the standing height in pixels, so `pixelHeight = ankleToNose ÷ (1 − 0.06)` and
/// `metresPerPixel = height ÷ pixelHeight`. That is the scale where the runner STOOD. If they then run past
/// nearer to or further from the camera, every length in the clip is scaled by the same factor as their leg, so
/// the standing scale is multiplied by `standing leg pixels ÷ running leg pixels`.
public struct StandingHeightScaleSource: ScaleSource {
    public var configuration: GaitConfiguration

    public init(configuration: GaitConfiguration = GaitConfiguration()) {
        self.configuration = configuration
    }

    public func estimate(_ context: ScaleContext) -> ScaleEstimate? {
        guard let height = context.profile.heightMeters, height > 0, height.isFinite,
              let calibration = context.capture.calibration,
              calibration.ankleToNosePixels > 0, calibration.ankleToNosePixels.isFinite else { return nil }
        let headShare = min(0.5, max(0, configuration.headOffsetShareOfHeight))
        let pixelHeight = calibration.ankleToNosePixels / (1 - headShare)
        let standingScale = height / pixelHeight
        if let standingLeg = calibration.legLengthPixels, standingLeg > 0, standingLeg.isFinite,
           let runningLeg = context.runningLegLengthPixels, runningLeg > 0, runningLeg.isFinite {
            return ScaleEstimate(metersPerPixel: standingScale * standingLeg / runningLeg, method: .standingHeight,
                                 relativeUncertainty: configuration.standingScaleRelativeUncertainty)
        }
        return ScaleEstimate(metersPerPixel: standingScale, method: .standingHeight,
                             relativeUncertainty: configuration.uncorrectedStandingScaleRelativeUncertainty)
    }
}
