#if os(iOS)
import AVFoundation
import Core
import CoreMedia
import Foundation

/// Writes the clip as a QuickTime movie with ONE track: video. No sound is recorded, because none is captured.
///
/// The recorder takes every frame straight from the camera (`CameraSampleBufferConsumer`), on the capture queue,
/// so nothing at 240 fps waits on the coordinator. `append(_:)` from the coordinator is therefore ignored.
/// Frames arrive already upright from `CameraSession`, so the track needs no display transform.
public final class MovieClipRecorder: ClipRecorder, CameraSampleBufferConsumer, @unchecked Sendable {
    /// HEVC bits per pixel per frame; about 30 Mbit/s at 1080p and 240 fps.
    public static let bitsPerPixel = 0.06
    /// Ceiling on the average bit rate, bits per second.
    public static let maximumBitRate = 60_000_000.0

    // @unchecked Sendable: `state` (the writer, its input and the counters) is guarded by `lock`.
    private let camera: CameraSession
    private let lock = NSLock()
    private var state: State?

    private struct State {
        var request: ClipRecordingRequest
        var writer: AVAssetWriter
        var input: AVAssetWriterInput
        var firstTimestamp: CMTime?
        var lastTimestamp: CMTime?
        var frameCount = 0
        var droppedFrameCount = 0
        var failure: String?
    }

    public init(camera: CameraSession) {
        self.camera = camera
    }

    // MARK: ClipRecorder

    public func begin(_ request: ClipRecordingRequest) async throws {
        try startWriter(for: request)
        camera.addConsumer(self)
    }

    /// Ignored: frames come straight from the camera (see the type's description).
    public func append(_ frame: VideoFrame) async throws {}

    public func finish() async throws -> RecordedClip {
        camera.removeConsumer(self)
        guard let finished = takeState() else { throw ClipRecorderError.notRecording }
        guard finished.frameCount > 0, let first = finished.firstTimestamp, let last = finished.lastTimestamp else {
            finished.writer.cancelWriting()
            try? FileManager.default.removeItem(at: finished.request.outputURL)
            throw ClipRecorderError.nothingRecorded
        }
        if let failure = finished.failure {
            finished.writer.cancelWriting()
            throw ClipRecorderError.writingFailed(failure)
        }
        finished.input.markAsFinished()
        let writer = finished.writer
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            writer.finishWriting {
                continuation.resume()
            }
        }
        guard writer.status == .completed else {
            throw ClipRecorderError.writingFailed(writer.error.map { String(describing: $0) } ?? "the movie could not be finished")
        }
        let frameInterval = finished.request.nominalFPS > 0 ? 1 / finished.request.nominalFPS : 0
        return RecordedClip(url: finished.request.outputURL, frameCount: finished.frameCount,
                            durationSeconds: CMTimeGetSeconds(CMTimeSubtract(last, first)) + frameInterval,
                            droppedFrameCount: finished.droppedFrameCount)
    }

    public func discard() async {
        camera.removeConsumer(self)
        guard let abandoned = takeState() else { return }
        abandoned.writer.cancelWriting()
        try? FileManager.default.removeItem(at: abandoned.request.outputURL)
    }

    // MARK: CameraSampleBufferConsumer (capture queue)

    public func consume(_ sampleBuffer: CMSampleBuffer) {
        lock.lock()
        defer { lock.unlock() }
        guard var current = state, current.failure == nil else { return }
        let timestamp = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        if current.firstTimestamp == nil {
            guard current.writer.startWriting() else {
                current.failure = current.writer.error.map { String(describing: $0) } ?? "the movie could not be started"
                state = current
                return
            }
            current.writer.startSession(atSourceTime: timestamp)
            current.firstTimestamp = timestamp
        }
        if current.input.isReadyForMoreMediaData, current.input.append(sampleBuffer) {
            current.frameCount += 1
            current.lastTimestamp = timestamp
        } else if current.writer.status == .failed {
            current.failure = current.writer.error.map { String(describing: $0) } ?? "the movie could not be written"
        } else {
            current.droppedFrameCount += 1
        }
        state = current
    }

    public func cameraDidStop() {}

    // MARK: Internals

    private func startWriter(for request: ClipRecordingRequest) throws {
        lock.lock()
        defer { lock.unlock() }
        guard state == nil else { throw ClipRecorderError.alreadyRecording }
        // The writer refuses to write over an existing file.
        try? FileManager.default.removeItem(at: request.outputURL)
        do {
            let writer = try AVAssetWriter(outputURL: request.outputURL, fileType: .mov)
            let input = AVAssetWriterInput(mediaType: .video, outputSettings: Self.videoSettings(for: request))
            input.expectsMediaDataInRealTime = true
            guard writer.canAdd(input) else { throw ClipRecorderError.writingFailed("the movie writer rejected the video settings") }
            writer.add(input)
            state = State(request: request, writer: writer, input: input)
        } catch let error as ClipRecorderError {
            throw error
        } catch {
            throw ClipRecorderError.writingFailed(String(describing: error))
        }
    }

    private func takeState() -> State? {
        lock.lock()
        defer { lock.unlock() }
        let current = state
        state = nil
        return current
    }

    /// HEVC at the clip's size and frame rate, with a key frame at least once a second.
    static func videoSettings(for request: ClipRecordingRequest) -> [String: Any] {
        let frameRate = max(1, request.nominalFPS)
        let bitRate = min(maximumBitRate, request.size.width * request.size.height * frameRate * bitsPerPixel)
        let compression: [String: Any] = [
            AVVideoAverageBitRateKey: Int(bitRate),
            AVVideoExpectedSourceFrameRateKey: Int(frameRate.rounded()),
            AVVideoMaxKeyFrameIntervalKey: Int(frameRate.rounded()),
        ]
        return [
            AVVideoCodecKey: AVVideoCodecType.hevc,
            AVVideoWidthKey: Int(request.size.width),
            AVVideoHeightKey: Int(request.size.height),
            AVVideoCompressionPropertiesKey: compression,
        ]
    }
}
#endif
