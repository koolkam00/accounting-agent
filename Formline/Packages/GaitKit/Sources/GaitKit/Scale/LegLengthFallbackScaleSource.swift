import Core
import Foundation

/// The fallback when there is no standing calibration: the runner's leg in the clip against the leg length from
/// their profile (override, or 0.53 × height). Always carries a larger uncertainty.
///
/// The profile's leg length is floor→hip, while the pixels measured in a clip run hip→knee→ankle, so the ankle's
/// height above the floor (0.039 × height) is taken off first. With only a leg-length override and no height,
/// the same proportion of the leg is used (0.039 ÷ 0.53).
public struct LegLengthFallbackScaleSource: ScaleSource {
    public var configuration: GaitConfiguration

    public init(configuration: GaitConfiguration = GaitConfiguration()) {
        self.configuration = configuration
    }

    public func estimate(_ context: ScaleContext) -> ScaleEstimate? {
        guard let legLength = context.profile.legLengthMeters, legLength > 0, legLength.isFinite,
              let runningLeg = context.runningLegLengthPixels, runningLeg > 0, runningLeg.isFinite else { return nil }
        let ankleHeight: Double
        if let height = context.profile.heightMeters, height > 0, height.isFinite {
            ankleHeight = configuration.ankleHeightShareOfHeight * height
        } else {
            ankleHeight = configuration.ankleHeightShareOfHeight / RunnerProfile.legLengthToHeightRatio * legLength
        }
        let hipToAnkle = legLength - ankleHeight
        guard hipToAnkle > 0 else { return nil }
        return ScaleEstimate(metersPerPixel: hipToAnkle / runningLeg, method: .legLengthFallback,
                             relativeUncertainty: configuration.legLengthFallbackRelativeUncertainty)
    }
}
