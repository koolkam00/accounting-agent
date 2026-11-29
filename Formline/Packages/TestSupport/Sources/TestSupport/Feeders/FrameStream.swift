import Core
import Foundation

/// How fast a synthetic source hands out its frames.
public enum SyntheticFramePacing: Sendable, Equatable {
    /// All frames are available at once. The default, and the only pacing tests should use.
    case immediate
    /// Frames arrive at their timestamps divided by `speed` (1 = real time), like a live camera.
    /// A speed that is not a positive finite number is replaced by 1.
    case realTime(speed: Double)
}

/// Shared stream builder for the synthetic frame sources.
enum FrameStream {
    /// Suspends the calling task for a number of nanoseconds; throws when the task is cancelled.
    typealias Sleeper = @Sendable (UInt64) async throws -> Void

    /// Most frames a replayed clip is padded to (600 s at 1000 fps, the generator's own limit). A clip file that
    /// claims a longer duration is replayed up to here, so a damaged file cannot ask for unbounded memory.
    static let maximumFrameCount = SyntheticRunnerConfig.maximumFrameCount
    /// Longest pause between two frames in real-time pacing, seconds. Guards against absurd timestamps.
    static let maximumWaitSeconds = 60.0

    /// The pause before a frame in real-time pacing, nanoseconds: the timestamp gap divided by the playback
    /// rate. 0 for gaps that are not positive finite numbers; never more than `maximumWaitSeconds`.
    static func waitNanoseconds(from previous: TimeInterval, to current: TimeInterval, rate: Double) -> UInt64 {
        let wait = (current - previous) / rate
        guard wait.isFinite, wait > 0 else { return 0 }
        return UInt64((min(wait, maximumWaitSeconds) * 1_000_000_000).rounded())
    }

    /// A stream that yields `frames` in order and then either finishes or throws `failure`.
    /// - Parameter sleep: how real-time pacing waits; tests pass a recorder so that nothing really sleeps.
    static func make(_ frames: [VideoFrame], pacing: SyntheticFramePacing, failure: (any Error & Sendable)? = nil,
                     sleep: @escaping Sleeper = { try await Task.sleep(nanoseconds: $0) })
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
                        let wait = waitNanoseconds(from: previous, to: frame.timestamp, rate: rate)
                        previous = frame.timestamp
                        if wait > 0 {
                            do {
                                try await sleep(wait)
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

    /// Number of frames a clip that lasts `durationSeconds` at `fps` holds: 0 for values that are not positive
    /// finite numbers, never more than `maximumFrameCount`.
    static func frameCount(durationSeconds: TimeInterval, fps: Double) -> Int {
        let frames = (durationSeconds * fps).rounded()
        guard frames.isFinite, frames > 0 else { return 0 }
        return Int(min(frames, Double(maximumFrameCount)))
    }

    /// Video frames for a pose track. With `totalFrameCount`, every frame index `0 ..< totalFrameCount` is emitted
    /// and indices the track does not contain carry an empty pose (nobody in the picture). Padding stops at
    /// `maximumFrameCount`; frames the track does contain are always emitted, whatever their index.
    static func videoFrames(for track: PoseTrack, totalFrameCount: Int?) -> [VideoFrame] {
        func frame(_ pose: PoseFrame) -> VideoFrame {
            VideoFrame(index: pose.index, timestamp: pose.timestamp, size: track.imageSize, payload: .syntheticPose(pose))
        }
        guard let requested = totalFrameCount, track.nominalFPS > 0, track.nominalFPS.isFinite else { return track.frames.map(frame) }
        let total = min(requested, maximumFrameCount)
        var result: [VideoFrame] = []
        result.reserveCapacity(max(total, track.frames.count))
        var next = 0
        for pose in track.frames {
            while next < pose.index, next < total {
                result.append(frame(PoseFrame(index: next, timestamp: Double(next) / track.nominalFPS, joints: [:])))
                next += 1
            }
            result.append(frame(pose))
            if pose.index >= next { next = pose.index < Int.max ? pose.index + 1 : Int.max }
        }
        while next < total {
            result.append(frame(PoseFrame(index: next, timestamp: Double(next) / track.nominalFPS, joints: [:])))
            next += 1
        }
        return result
    }
}
