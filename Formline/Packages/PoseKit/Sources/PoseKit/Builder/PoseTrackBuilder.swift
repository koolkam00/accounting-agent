import Core
import Foundation

/// Turns a clip into the runner's RAW pose track: pose detection on every frame, the runner picked and followed
/// (`RunnerTracker`), heel/toe keypoints merged in when they are available. Nothing is smoothed here — gait events
/// need the unfiltered points (spec §4.6.1); `PoseSmoother` makes the smoothed copy.
///
/// Everything runs on this device. The builder itself touches no network and no file.
public struct PoseTrackBuilder: Sendable {
    /// What can be tuned about a build; the defaults are what analysis uses.
    public struct Configuration: Sendable, Equatable {
        /// How the runner is told apart from other people in the picture.
        public var tracker: RunnerTracker.Configuration
        /// `PoseTrack.source` to record. `nil` (default) = `.vision` when any frame carried an image,
        /// otherwise `.synthetic`. Set `.fixture` when replaying a stored clip file.
        public var source: PoseSource?
        /// Smallest progress increase worth reporting (0.01 = at most about a hundred callbacks per clip).
        public var progressStep: Double

        /// The defaults: the standard tracker tuning, an inferred source, progress in steps of 1 %.
        public init(tracker: RunnerTracker.Configuration = RunnerTracker.Configuration(), source: PoseSource? = nil,
                    progressStep: Double = 0.01) {
            self.tracker = tracker
            self.source = source
            self.progressStep = progressStep
        }
    }

    /// Finds every person in a frame (Vision on a device, the synthetic detector in the simulator).
    public let poseProvider: any PoseProvider
    /// Source of heel/toe keypoints; the MVP passes `UnavailableFootKeypointProvider`.
    public let footProvider: any FootKeypointProvider
    /// The flag snapshot this builder works under (only `footPose` is read).
    public let flags: FeatureFlags
    /// Tracker tuning, the recorded `PoseSource` and the progress step.
    public let configuration: Configuration

    /// A builder over the given providers. Nothing is read or detected until `buildTrack(from:progress:)`.
    public init(poseProvider: any PoseProvider, footProvider: any FootKeypointProvider, flags: FeatureFlags,
                configuration: PoseTrackBuilder.Configuration = .init()) {
        self.poseProvider = poseProvider
        self.footProvider = footProvider
        self.flags = flags
        self.configuration = configuration
    }

    /// Heel/toe keypoints are used only when flag `footPose` is on AND the provider says it is available
    /// (spec §4.1: otherwise the [F] metrics fall back to the ankle).
    public var usesFootKeypoints: Bool {
        flags.isEnabled(.footPose) && footProvider.isAvailable
    }

    /// What to record in `AnalysisVersion.poseModel`: the body model's identifier, plus the foot model's when it
    /// is in use — e.g. "vision-body-2d" or "vision-body-2d+footpose-1".
    public var poseModelIdentifier: String {
        guard usesFootKeypoints, let foot = footProvider.modelIdentifier, !foot.isEmpty else { return poseProvider.modelIdentifier }
        return poseProvider.modelIdentifier + "+" + foot
    }

    /// RAW track: runner selected/tracked, foot keypoints merged when flag `footPose` is on and the provider is
    /// available. No smoothing.
    ///
    /// - The result's `nominalFPS` and `imageSize` come from `source.describe()`. Frames in which the runner was
    ///   not found are omitted; every kept frame carries the video frame's own `index` and `timestamp`.
    /// - Heel/toe joints appear only through the foot provider (any the body detector returns are dropped), and
    ///   `hasFootKeypoints` is true only when at least one actually arrived.
    /// - A frame whose timestamp is not later than the previous frame's is skipped, so timestamps always ascend.
    /// - `progress` is called on the calling task with values that never decrease: 0 first, 1 last. In between it
    ///   follows frames read ÷ frames expected when the source knows its duration; a live source reports only 0 and 1.
    /// - Throws `CancellationError` as soon as the task is cancelled (checked on entry and before every frame), and
    ///   rethrows any error from the source or from either provider unchanged. No partial track is ever returned.
    public func buildTrack(from source: any FrameSource, progress: (@Sendable (Double) -> Void)? = nil) async throws -> PoseTrack {
        try Task.checkCancellation()
        let description = try await source.describe()
        var reporter = ProgressReporter(description: description, step: configuration.progressStep, report: progress)
        reporter.start()

        let mergesFeet = usesFootKeypoints
        var observations: [RunnerTracker.Observation] = []
        var sawImage = false
        var lastTimestamp: TimeInterval?
        for try await frame in source.frames() {
            try Task.checkCancellation()
            // A frame that does not move forward in time is read past (it still counts towards progress).
            let isInOrder = frame.timestamp.isFinite && (lastTimestamp.map { frame.timestamp > $0 } ?? true)
            if isInOrder {
                lastTimestamp = frame.timestamp
                if case .image = frame.payload { sawImage = true }
                let people = try await people(in: frame, mergingFeet: mergesFeet)
                if !people.isEmpty {
                    observations.append(RunnerTracker.Observation(timestamp: frame.timestamp, people: people))
                }
            }
            // Only reached when the frame was dealt with: a frame that failed is never reported as progress.
            reporter.frameDone()
        }
        // A cancelled stream simply ends; make sure that is never mistaken for the end of the clip.
        try Task.checkCancellation()

        let frames = RunnerTracker.runnerFrames(in: observations, configuration: configuration.tracker)
        let hasFeet = mergesFeet && frames.contains { frame in frame.joints.keys.contains(where: \.isFootModelJoint) }
        let track = PoseTrack(frames: frames, nominalFPS: description.nominalFPS, imageSize: description.size,
                              hasFootKeypoints: hasFeet, source: configuration.source ?? (sawImage ? .vision : .synthetic))
        reporter.finish()
        return track
    }

    /// Everyone in one frame who counts as a person, stamped with the video frame's index and timestamp, with
    /// heel/toe joints from the foot provider when they are in use.
    private func people(in frame: VideoFrame, mergingFeet: Bool) async throws -> [PoseFrame] {
        var people: [PoseFrame] = []
        for detected in try await poseProvider.poses(in: frame) {
            var person = PoseFrame(index: frame.index, timestamp: frame.timestamp, joints: Self.bodyJoints(of: detected))
            guard RunnerTracker.isPerson(person, configuration: configuration.tracker) else { continue }
            if mergingFeet {
                // The runner is only known once the whole clip has been seen, and frames cannot be kept
                // until then, so feet are looked up for everyone who could still turn out to be the runner.
                let feet = try await footProvider.footKeypoints(in: frame, body: person)
                for (joint, keypoint) in feet where joint.isFootModelJoint && Self.isUsable(keypoint) {
                    person.joints[joint] = keypoint
                }
            }
            people.append(person)
        }
        return people
    }

    /// The body detector's joints without heel/toe joints and without unusable values.
    private static func bodyJoints(of pose: PoseFrame) -> [JointName: Keypoint] {
        pose.joints.filter { !$0.key.isFootModelJoint && isUsable($0.value) }
    }

    private static func isUsable(_ keypoint: Keypoint) -> Bool {
        keypoint.x.isFinite && keypoint.y.isFinite && keypoint.confidence.isFinite
    }
}
