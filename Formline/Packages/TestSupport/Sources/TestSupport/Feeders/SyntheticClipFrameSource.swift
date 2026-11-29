import Core
import Foundation

/// Replays a recorded clip file (`*.formlineclip.json`) as video frames with `.syntheticPose` payloads.
/// Frame indices missing from the clip are emitted with an empty pose, as for a clip with nobody in view.
public struct SyntheticClipFrameSource: FrameSource {
    public let clip: SyntheticClipFile
    public let pacing: SyntheticFramePacing

    public init(clip: SyntheticClipFile, pacing: SyntheticFramePacing = .immediate) {
        self.clip = clip
        self.pacing = pacing
    }

    public init(url: URL, pacing: SyntheticFramePacing = .immediate) throws {
        self.init(clip: try SyntheticClipFile.read(from: url), pacing: pacing)
    }

    public init(data: Data, pacing: SyntheticFramePacing = .immediate) throws {
        self.init(clip: try SyntheticClipFile.decode(data), pacing: pacing)
    }

    /// Frames in the clip: from the capture's duration when it is known, else up to the last recorded frame.
    public var totalFrameCount: Int {
        let recorded = (clip.track.frames.last?.index ?? -1) + 1
        guard let capture = clip.capture, clip.track.nominalFPS > 0 else { return recorded }
        return max(recorded, Int((capture.durationSeconds * clip.track.nominalFPS).rounded()))
    }

    public func describe() async throws -> FrameSourceDescription {
        let fps = clip.track.nominalFPS
        let duration = clip.capture?.durationSeconds ?? (fps > 0 ? Double(totalFrameCount) / fps : 0)
        return FrameSourceDescription(nominalFPS: fps, size: clip.track.imageSize, durationSeconds: duration, isLive: false)
    }

    public func frames() -> AsyncThrowingStream<VideoFrame, any Error> {
        FrameStream.make(FrameStream.videoFrames(for: clip.track, totalFrameCount: totalFrameCount), pacing: pacing)
    }
}
