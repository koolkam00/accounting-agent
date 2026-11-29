import Core
import Foundation

/// Replays a recorded clip file (`*.formlineclip.json`) as video frames with `.syntheticPose` payloads.
/// Frame indices missing from the clip are emitted with an empty pose, as for a clip with nobody in view.
public struct SyntheticClipFrameSource: FrameSource {
    /// The clip being replayed.
    public let clip: SyntheticClipFile
    /// How fast frames are handed out.
    public let pacing: SyntheticFramePacing

    /// Replays a clip that is already in memory.
    public init(clip: SyntheticClipFile, pacing: SyntheticFramePacing = .immediate) {
        self.clip = clip
        self.pacing = pacing
    }

    /// Replays a clip file. Throws what `SyntheticClipFile.read(from:)` throws.
    public init(url: URL, pacing: SyntheticFramePacing = .immediate) throws {
        self.init(clip: try SyntheticClipFile.read(from: url), pacing: pacing)
    }

    /// Replays clip JSON. Throws what `SyntheticClipFile.decode(_:)` throws.
    public init(data: Data, pacing: SyntheticFramePacing = .immediate) throws {
        self.init(clip: try SyntheticClipFile.decode(data), pacing: pacing)
    }

    /// Frames in the clip: from the capture's duration when it is known, else up to the last recorded frame.
    /// Never negative and never more than 600 000 (600 s at 1000 fps), whatever a damaged file claims.
    public var totalFrameCount: Int {
        let lastIndex = clip.track.frames.last?.index ?? -1
        let recorded = min(max(lastIndex, -1), FrameStream.maximumFrameCount - 1) + 1
        guard let capture = clip.capture else { return recorded }
        return max(recorded, FrameStream.frameCount(durationSeconds: capture.durationSeconds, fps: clip.track.nominalFPS))
    }

    /// `FrameSource`: the clip's frame rate and size, and the capture's duration when it is known.
    public func describe() async throws -> FrameSourceDescription {
        let fps = clip.track.nominalFPS
        let duration = clip.capture?.durationSeconds ?? (fps > 0 && fps.isFinite ? Double(totalFrameCount) / fps : 0)
        return FrameSourceDescription(nominalFPS: fps, size: clip.track.imageSize, durationSeconds: duration, isLive: false)
    }

    /// `FrameSource`: one frame per frame index `0 ..< totalFrameCount`, in order.
    public func frames() -> AsyncThrowingStream<VideoFrame, any Error> {
        FrameStream.make(FrameStream.videoFrames(for: clip.track, totalFrameCount: totalFrameCount), pacing: pacing)
    }
}
