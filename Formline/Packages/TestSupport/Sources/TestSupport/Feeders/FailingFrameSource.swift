import Core
import Foundation

/// A frame source that breaks: it delivers the first `failAfter` frames of another list and then throws.
/// `describe()` can be made to fail as well.
public struct FailingFrameSource: FrameSource {
    /// Thrown by default when no other error is supplied.
    public struct Failure: Error, Equatable, Sendable {
        /// Frames the consumer received before the failure.
        public var framesDelivered: Int

        /// A failure after `framesDelivered` frames.
        public init(framesDelivered: Int) {
            self.framesDelivered = framesDelivered
        }
    }

    /// The frames the source would deliver if it did not break.
    public let videoFrames: [VideoFrame]
    /// What `describe()` reports (unless `failsOnDescribe`).
    public let description: FrameSourceDescription
    /// Number of frames delivered before the stream throws.
    public let failAfter: Int
    /// When `true`, `describe()` throws as well.
    public let failsOnDescribe: Bool
    private let customError: (any Error & Sendable)?

    /// - Parameters:
    ///   - failAfter: number of frames delivered before the stream throws (0 = it throws immediately).
    ///   - error: the error to throw; `Failure(framesDelivered:)` when `nil`.
    public init(poses: [PoseFrame] = [], nominalFPS: Double = 240, size: PixelSize = PixelSize(width: 1920, height: 1080),
                failAfter: Int, error: (any Error & Sendable)? = nil, failsOnDescribe: Bool = false) {
        let source = ArrayFrameSource(poses: poses, nominalFPS: nominalFPS, size: size)
        videoFrames = source.videoFrames
        description = source.description
        self.failAfter = max(0, failAfter)
        self.failsOnDescribe = failsOnDescribe
        customError = error
    }

    /// A synthetic clip that breaks off after `failAfter` frames.
    public init(run: SyntheticRun, failAfter: Int, error: (any Error & Sendable)? = nil) {
        self.init(poses: run.track.frames, nominalFPS: run.track.nominalFPS, size: run.track.imageSize, failAfter: failAfter, error: error)
    }

    private var delivered: [VideoFrame] { Array(videoFrames.prefix(failAfter)) }
    private var error: any Error & Sendable { customError ?? Failure(framesDelivered: delivered.count) }

    /// `FrameSource`: the description, or the error when `failsOnDescribe` is set.
    public func describe() async throws -> FrameSourceDescription {
        if failsOnDescribe { throw error }
        return description
    }

    /// `FrameSource`: the first `failAfter` frames, then the stream throws.
    public func frames() -> AsyncThrowingStream<VideoFrame, any Error> {
        FrameStream.make(delivered, pacing: .immediate, failure: error)
    }
}
