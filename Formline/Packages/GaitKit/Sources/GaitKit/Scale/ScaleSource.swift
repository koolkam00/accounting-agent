import Core
import Foundation

/// What a scale source may look at.
public struct ScaleContext: Sendable, Equatable {
    public var capture: CaptureMetadata
    public var profile: RunnerProfile
    /// Median thigh + shank (hip→knee→ankle) of the near leg while running, pixels. `nil` when no leg was measurable.
    public var runningLegLengthPixels: Double?

    public init(capture: CaptureMetadata, profile: RunnerProfile, runningLegLengthPixels: Double?) {
        self.capture = capture
        self.profile = profile
        self.runningLegLengthPixels = runningLegLengthPixels
    }
}

/// One way of converting pixels to metres in the runner's plane. `ScaleEstimator` tries the sources in the
/// priority order of spec §4.1 and takes the first answer.
public protocol ScaleSource: Sendable {
    /// `nil` when this source cannot say; it must never guess.
    func estimate(_ context: ScaleContext) -> ScaleEstimate?
}

/// [v2] Spec §4.1 priority 1: "Treadmill belt calibration or a known object". Protocol only, behind
/// `FeatureFlag.referenceObjectScale`; there is no implementation.
public protocol ReferenceObjectScaleSource: ScaleSource {}

/// Spec §4.1 priority 3: "LiDAR depth at the runner plane (flag `lidarScale`, off in MVP)". Protocol only;
/// there is no implementation.
public protocol LidarScaleSource: ScaleSource {}
