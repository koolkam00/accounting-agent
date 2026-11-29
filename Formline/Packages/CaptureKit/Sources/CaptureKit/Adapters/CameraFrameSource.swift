#if os(iOS)
import AVFoundation
import Core
import CoreMedia
import CoreVideo
import Foundation

/// The live camera as a `FrameSource`, at a reduced rate.
///
/// The live gates need a look at the picture a few times a second, not 240 times: this source passes on at most
/// `deliveryRate` frames per second and keeps only the two newest for a consumer that falls behind, so pose
/// detection can never hold back the camera. The recording does not go through here: `MovieClipRecorder` takes
/// every frame straight from the camera.
///
/// Frames carry their position in the camera's full-rate numbering and the time since the first frame seen.
public final class CameraFrameSource: FrameSource, CameraSampleBufferConsumer, @unchecked Sendable {
    public enum SourceError: Error, Equatable, Sendable {
        /// The system took the camera away (another app, a call) or the session failed.
        case cameraStopped
    }

    // @unchecked Sendable: `state` is guarded by `lock`.
    private let camera: CameraSession
    private let minimumInterval: TimeInterval
    private let lock = NSLock()
    private var state = State()

    private struct State {
        var continuation: AsyncThrowingStream<VideoFrame, any Error>.Continuation?
        var firstTimestamp: CMTime?
        var frameIndex = 0
        var lastDelivered: TimeInterval?
    }

    /// - Parameter deliveryRate: most frames per second passed on (30 by default).
    public init(camera: CameraSession, deliveryRate: Double = 30) {
        self.camera = camera
        minimumInterval = deliveryRate > 0 ? 1 / deliveryRate : 0
    }

    public func describe() async throws -> FrameSourceDescription {
        let selection = try await camera.configure()
        let long = Double(max(selection.format.width, selection.format.height))
        let short = Double(min(selection.format.width, selection.format.height))
        let size = camera.orientation.isLandscape ? PixelSize(width: long, height: short) : PixelSize(width: short, height: long)
        return FrameSourceDescription(nominalFPS: selection.frameRate, size: size, durationSeconds: nil, isLive: true)
    }

    /// Starts the camera if it is not running and delivers frames until the consumer stops listening.
    /// The camera itself is left running (the preview still needs it); stop it with `CameraSession.stop()`.
    public func frames() -> AsyncThrowingStream<VideoFrame, any Error> {
        let (stream, continuation) = AsyncThrowingStream<VideoFrame, any Error>.makeStream(bufferingPolicy: .bufferingNewest(2))
        let previous = withState { state -> AsyncThrowingStream<VideoFrame, any Error>.Continuation? in
            let previous = state.continuation
            state = State(continuation: continuation)
            return previous
        }
        previous?.finish()
        camera.addConsumer(self)
        continuation.onTermination = { [weak self] _ in
            guard let self else { return }
            self.camera.removeConsumer(self)
        }
        let camera = camera
        Task {
            do {
                try await camera.start()
            } catch {
                continuation.finish(throwing: error)
            }
        }
        return stream
    }

    // MARK: CameraSampleBufferConsumer (capture queue)

    public func consume(_ sampleBuffer: CMSampleBuffer) {
        guard let imageBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let timestamp = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        let minimumInterval = minimumInterval
        let due = withState { state -> (continuation: AsyncThrowingStream<VideoFrame, any Error>.Continuation, index: Int, seconds: TimeInterval)? in
            let origin = state.firstTimestamp ?? timestamp
            state.firstTimestamp = origin
            let seconds = CMTimeGetSeconds(CMTimeSubtract(timestamp, origin))
            let index = state.frameIndex
            state.frameIndex += 1
            guard let continuation = state.continuation, seconds.isFinite else { return nil }
            // Half a frame of slack at the delivery rate, so "every eighth frame" is not missed by rounding.
            if let last = state.lastDelivered, seconds - last < minimumInterval * 0.95 { return nil }
            state.lastDelivered = seconds
            return (continuation, index, seconds)
        }
        guard let due else { return }
        let size = PixelSize(width: Double(CVPixelBufferGetWidth(imageBuffer)), height: Double(CVPixelBufferGetHeight(imageBuffer)))
        due.continuation.yield(VideoFrame(index: due.index, timestamp: due.seconds, size: size, payload: .image(PlatformImage(imageBuffer))))
    }

    public func cameraDidStop() {
        let continuation = withState { state -> AsyncThrowingStream<VideoFrame, any Error>.Continuation? in
            let continuation = state.continuation
            state.continuation = nil
            return continuation
        }
        continuation?.finish(throwing: SourceError.cameraStopped)
    }

    private func withState<T>(_ body: (inout State) -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body(&state)
    }
}
#endif
