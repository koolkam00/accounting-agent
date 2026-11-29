import Core
import Foundation

/// Feeds a synthetic clip to the pipeline as video frames whose payload is `.syntheticPose` (contract B4).
///
/// By default it behaves like a recorded clip: every frame index of the clip is emitted, and frames in which the
/// runner is not in view (or the detector found nobody) carry an EMPTY pose, for which `SyntheticPoseProvider`
/// returns no person. Pacing is immediate unless real time is requested.
public struct SyntheticFrameSource: FrameSource {
    /// The poses carried by the frames.
    public let track: PoseTrack
    /// Number of video frames in the clip; `nil` emits only the frames present in `track`.
    public let totalFrameCount: Int?
    /// Clip duration reported by `describe()`; `nil` derives it from the frame count.
    public let durationSeconds: TimeInterval?
    /// How fast frames are handed out.
    public let pacing: SyntheticFramePacing

    /// Replays the track the "camera" saw (`run.track`).
    public init(run: SyntheticRun, emitsEmptyFrames: Bool = true, pacing: SyntheticFramePacing = .immediate) {
        track = run.track
        totalFrameCount = emitsEmptyFrames ? run.config.frameCount : nil
        durationSeconds = run.config.durationSeconds
        self.pacing = pacing
    }

    /// Generates the run for a configuration and replays it.
    public init(config: SyntheticRunnerConfig, emitsEmptyFrames: Bool = true, pacing: SyntheticFramePacing = .immediate) throws {
        self.init(run: try SyntheticRunner(config: config).generate(), emitsEmptyFrames: emitsEmptyFrames, pacing: pacing)
    }

    /// Replays any pose track. `totalFrameCount` pads missing frame indices with empty poses.
    public init(track: PoseTrack, totalFrameCount: Int? = nil, durationSeconds: TimeInterval? = nil, pacing: SyntheticFramePacing = .immediate) {
        self.track = track
        self.totalFrameCount = totalFrameCount
        self.durationSeconds = durationSeconds
        self.pacing = pacing
    }

    /// `FrameSource`: the track's frame rate and size and the clip duration; never live.
    public func describe() async throws -> FrameSourceDescription {
        FrameSourceDescription(nominalFPS: track.nominalFPS, size: track.imageSize,
                               durationSeconds: durationSeconds ?? defaultDuration, isLive: false)
    }

    /// `FrameSource`: the clip's frames in index order, with empty poses where nobody is in view.
    public func frames() -> AsyncThrowingStream<VideoFrame, any Error> {
        FrameStream.make(FrameStream.videoFrames(for: track, totalFrameCount: totalFrameCount), pacing: pacing)
    }

    private var defaultDuration: TimeInterval {
        if let totalFrameCount, track.nominalFPS > 0 { return Double(totalFrameCount) / track.nominalFPS }
        guard let last = track.frames.last, track.nominalFPS > 0 else { return 0 }
        return last.timestamp + 1 / track.nominalFPS
    }
}
