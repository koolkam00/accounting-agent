import Core
import Foundation

/// How fast a synthetic source hands out its frames.
public enum SyntheticFramePacing: Sendable, Equatable {
    /// All frames are available at once. The default, and the only pacing tests should use.
    case immediate
    /// Frames arrive at their timestamps divided by `speed` (1 = real time), like a live camera.
    case realTime(speed: Double)
}

/// Shared stream builder for the synthetic frame sources.
enum FrameStream {
    /// A stream that yields `frames` in order and then either finishes or throws `failure`.
    static func make(_ frames: [VideoFrame], pacing: SyntheticFramePacing, failure: (any Error & Sendable)? = nil)
        -> AsyncThrowingStream<VideoFrame, any Error> {
        switch pacing {
        case .immediate:
            return AsyncThrowingStream { continuation in
                for frame in frames { continuation.yield(frame) }
                continuation.finish(throwing: failure)
            }
        case .realTime(let speed):
            let rate = speed.isFinite && speed > 0 ? speed : 1
            return AsyncThrowingStream { continuation in
                let task = Task {
                    var previous = frames.first?.timestamp ?? 0
                    for frame in frames {
                        let wait = (frame.timestamp - previous) / rate
                        previous = frame.timestamp
                        if wait > 0 {
                            do {
                                try await Task.sleep(nanoseconds: UInt64((wait * 1_000_000_000).rounded()))
                            } catch {
                                continuation.finish()
                                return
                            }
                        }
                        if Task.isCancelled { break }
                        continuation.yield(frame)
                    }
                    continuation.finish(throwing: failure)
                }
                continuation.onTermination = { _ in task.cancel() }
            }
        }
    }

    /// Video frames for a pose track. With `totalFrameCount`, every frame index `0 ..< totalFrameCount` is emitted
    /// and indices the track does not contain carry an empty pose (nobody in the picture).
    static func videoFrames(for track: PoseTrack, totalFrameCount: Int?) -> [VideoFrame] {
        func frame(_ pose: PoseFrame) -> VideoFrame {
            VideoFrame(index: pose.index, timestamp: pose.timestamp, size: track.imageSize, payload: .syntheticPose(pose))
        }
        guard let total = totalFrameCount, track.nominalFPS > 0 else { return track.frames.map(frame) }
        var result: [VideoFrame] = []
        result.reserveCapacity(max(total, track.frames.count))
        var next = 0
        for pose in track.frames {
            while next < pose.index, next < total {
                result.append(frame(PoseFrame(index: next, timestamp: Double(next) / track.nominalFPS, joints: [:])))
                next += 1
            }
            result.append(frame(pose))
            next = max(next, pose.index + 1)
        }
        while next < total {
            result.append(frame(PoseFrame(index: next, timestamp: Double(next) / track.nominalFPS, joints: [:])))
            next += 1
        }
        return result
    }
}
