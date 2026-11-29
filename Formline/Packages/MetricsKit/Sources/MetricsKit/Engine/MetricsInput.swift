import Core
import Foundation

/// Everything `MetricsEngine` needs for one clip.
public struct MetricsInput: Sendable {
    /// The track as detected. Only its keypoint CONFIDENCES are read (smoothing must not polish those).
    public var rawTrack: PoseTrack
    /// The 1-€-smoothed track (`PoseSmoother`), frame for frame aligned with `rawTrack`. All positions come from it.
    public var smoothedTrack: PoseTrack
    /// Events, steps, passes, scale and speed from GaitKit. Event frame indices refer to both tracks.
    public var gait: GaitAnalysis
    public var capture: CaptureMetadata
    public var profile: RunnerProfile
    public var flags: FeatureFlags
    /// The runner's rolling bands, when at least 3 comparable sessions exist (`PersonalBaselineBuilder`).
    public var baseline: PersonalBaseline?

    public init(rawTrack: PoseTrack, smoothedTrack: PoseTrack, gait: GaitAnalysis, capture: CaptureMetadata,
                profile: RunnerProfile, flags: FeatureFlags = .defaults, baseline: PersonalBaseline? = nil) {
        self.rawTrack = rawTrack
        self.smoothedTrack = smoothedTrack
        self.gait = gait
        self.capture = capture
        self.profile = profile
        self.flags = flags
        self.baseline = baseline
    }
}
