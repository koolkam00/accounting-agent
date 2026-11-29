import Core
import Foundation

/// A frame source over any hand-made list of poses (or ready-made video frames).
public struct ArrayFrameSource: FrameSource {
    /// The frames this source delivers, in order.
    public let videoFrames: [VideoFrame]
    /// What `describe()` reports.
    public let description: FrameSourceDescription

    /// Each pose becomes one frame with a `.syntheticPose` payload, in the order given.
    public init(poses: [PoseFrame], nominalFPS: Double, size: PixelSize = PixelSize(width: 1920, height: 1080),
                durationSeconds: TimeInterval? = nil, isLive: Bool = false) {
        videoFrames = poses.map { VideoFrame(index: $0.index, timestamp: $0.timestamp, size: size, payload: .syntheticPose($0)) }
        description = FrameSourceDescription(nominalFPS: nominalFPS, size: size,
                                             durationSeconds: isLive ? nil : (durationSeconds ?? Self.duration(of: poses, fps: nominalFPS)),
                                             isLive: isLive)
    }

    /// Ready-made video frames (any payload) with an explicit description.
    public init(frames: [VideoFrame], description: FrameSourceDescription) {
        videoFrames = frames
        self.description = description
    }

    /// `FrameSource`: the stored description.
    public func describe() async throws -> FrameSourceDescription { description }

    /// `FrameSource`: every frame at once, then the stream finishes.
    public func frames() -> AsyncThrowingStream<VideoFrame, any Error> {
        FrameStream.make(videoFrames, pacing: .immediate)
    }

    private static func duration(of poses: [PoseFrame], fps: Double) -> TimeInterval {
        guard let first = poses.first, let last = poses.last else { return 0 }
        return last.timestamp - first.timestamp + (fps > 0 ? 1 / fps : 0)
    }
}
