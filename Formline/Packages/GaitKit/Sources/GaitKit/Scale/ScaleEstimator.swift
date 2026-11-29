import Core
import Foundation

/// Pixels → metres, in the priority order of spec §4.1:
/// 1. reference object / treadmill belt calibration — [v2], flag `referenceObjectScale`, no implementation;
/// 2. the runner's height against the standing calibration, corrected by the leg-length ratio;
/// 3. LiDAR depth at the runner plane — flag `lidarScale`, no implementation;
/// 4. fallback without a calibration: the leg in the clip against the profile's leg length.
///
/// With no height and no leg-length override there is no scale at all: the answer is `nil`, never a guess.
public struct ScaleEstimator: Sendable {
    public var configuration: GaitConfiguration
    /// Consulted first, and only while flag `referenceObjectScale` is on. `nil` in every shipping configuration.
    public var referenceObject: (any ReferenceObjectScaleSource)?
    /// Consulted after the standing-height source, and only while flag `lidarScale` is on. `nil` until one exists.
    public var lidar: (any LidarScaleSource)?

    public init(configuration: GaitConfiguration = GaitConfiguration(), referenceObject: (any ReferenceObjectScaleSource)? = nil,
                lidar: (any LidarScaleSource)? = nil) {
        self.configuration = configuration
        self.referenceObject = referenceObject
        self.lidar = lidar
    }

    /// The sources that apply under these flags, highest priority first.
    public func sources(flags: FeatureFlags) -> [any ScaleSource] {
        var sources: [any ScaleSource] = []
        if flags.isEnabled(.referenceObjectScale), let referenceObject { sources.append(referenceObject) }
        sources.append(StandingHeightScaleSource(configuration: configuration))
        if flags.isEnabled(.lidarScale), let lidar { sources.append(lidar) }
        sources.append(LegLengthFallbackScaleSource(configuration: configuration))
        return sources
    }

    public func estimate(_ context: ScaleContext, flags: FeatureFlags) -> ScaleEstimate? {
        for source in sources(flags: flags) {
            if let estimate = source.estimate(context), estimate.metersPerPixel.isFinite, estimate.metersPerPixel > 0 { return estimate }
        }
        return nil
    }
}
