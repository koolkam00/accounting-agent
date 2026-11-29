import Core
import Foundation

/// A generated clip: the pose track a camera and detector would have produced, the noise-free track behind it,
/// and exact ground truth measured on the continuous model.
public struct SyntheticRun: Sendable, Equatable {
    /// The configuration that produced this run.
    public var config: SyntheticRunnerConfig
    /// What the "camera" saw: keypoint noise, confidence, joint and frame dropouts applied.
    /// Frames with nobody in view (outdoor, between passes) and dropped frames are absent.
    public var track: PoseTrack
    /// Noise-free keypoints for every frame in which the runner is in view — the frames of `track` before frame
    /// dropout, with the same `index` and `timestamp` values. Confidences are the deterministic near/far/occlusion
    /// values without jitter. Joints that project outside the image are absent from both tracks.
    public var cleanTrack: PoseTrack
    /// Exact events and metric values for this clip.
    public var truth: SyntheticGroundTruth
    /// Consistent with the configuration: fps, view, environment, belt speed, gravity (from the roll), capture
    /// quality, fingerprint and, when enabled, the standing calibration.
    public var capture: CaptureMetadata
    /// The profile this runner would have entered (height, leg-length override).
    public var profile: RunnerProfile
    /// About one second of the runner standing still at the image centre, same camera, same detector model.
    /// Input for `StandingCalibrator` tests; the exact calibration it should recover is `standingCalibration`.
    public var standingFrames: [PoseFrame]
    /// The calibration measured on the noise-free standing pose (also attached to `capture` when enabled).
    public var standingCalibration: StandingCalibration

    /// Memberwise initialiser; runs normally come from `SyntheticRunner.generate()`.
    public init(config: SyntheticRunnerConfig, track: PoseTrack, cleanTrack: PoseTrack, truth: SyntheticGroundTruth,
                capture: CaptureMetadata, profile: RunnerProfile, standingFrames: [PoseFrame], standingCalibration: StandingCalibration) {
        self.config = config
        self.track = track
        self.cleanTrack = cleanTrack
        self.truth = truth
        self.capture = capture
        self.profile = profile
        self.standingFrames = standingFrames
        self.standingCalibration = standingCalibration
    }
}

/// Exact answers for a synthetic clip. Measured on the continuous noise-free model with the spec §4.2 definitions
/// (see `GroundTruthDefinitions`), not read back from the configuration and not quantised to frames.
public struct SyntheticGroundTruth: Codable, Sendable, Equatable {
    /// Every initial contact and toe-off of both feet that happens while the runner is in view, in time order.
    /// `time` is the exact model time; `frameIndex` is the position in `SyntheticRun.track.frames` of the frame
    /// nearest in time within the same pass; `keypointConfidence` is 1.
    public var events: [GaitEvent]
    /// One entry per pass through the frame (a treadmill clip has one). Frame indices are positions in
    /// `SyntheticRun.track.frames`. Events never span two passes.
    public var passes: [RunPass]
    /// True image scale in the runner's plane (1 ÷ pixels per metre). With camera yaw, along-travel pixel
    /// distances are additionally foreshortened by cos(yaw).
    public var metersPerPixel: Double
    /// True values in canonical units (`MetricID.unit`): S1, S2 (%LL), S3, S4, S5, S6, S7 (cm), S7.ratio (%),
    /// S8 (ms), S8.duty (%), S9, S11 speed (m/s) and step length (cm). Angle metrics use the steps of the side
    /// facing the camera in each pass, exactly as the pipeline is told to. A key is missing only when the clip is
    /// too short to contain what the metric needs.
    public var values: [MetricID: Double]
    /// S9 pattern for `values[.footStrikeAngle]`.
    public var footStrikePattern: FootStrikePattern

    /// Memberwise initialiser; ground truth normally comes from `SyntheticRunner.generate()`.
    public init(events: [GaitEvent], passes: [RunPass], metersPerPixel: Double, values: [MetricID: Double],
                footStrikePattern: FootStrikePattern) {
        self.events = events
        self.passes = passes
        self.metersPerPixel = metersPerPixel
        self.values = values
        self.footStrikePattern = footStrikePattern
    }

    /// The true value of one metric, when the clip can support it.
    public func value(_ metric: MetricID) -> Double? { values[metric] }

    /// S2 in centimetres for a runner profile (the canonical value is %LL).
    public func footLandingDistanceCm(legLengthCm: Double) -> Double? {
        values[.footLandingDistance].map { $0 * legLengthCm / 100 }
    }

    /// The initial contacts among `events`, in time order.
    public var initialContacts: [GaitEvent] { events.filter { $0.kind == .initialContact } }
    /// The toe-offs among `events`, in time order.
    public var toeOffs: [GaitEvent] { events.filter { $0.kind == .toeOff } }
}
