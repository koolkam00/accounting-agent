import Core
import Foundation

/// Everything gait analysis needs for one clip.
public struct GaitInput: Sendable {
    /// The RAW track (runner selected, no smoothing). Events are found on unfiltered points (§4.6.1).
    public var track: PoseTrack
    public var capture: CaptureMetadata
    public var profile: RunnerProfile
    public var flags: FeatureFlags

    public init(track: PoseTrack, capture: CaptureMetadata, profile: RunnerProfile, flags: FeatureFlags = .defaults) {
        self.track = track
        self.capture = capture
        self.profile = profile
        self.flags = flags
    }
}
