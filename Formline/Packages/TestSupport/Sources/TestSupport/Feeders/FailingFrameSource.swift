import Core
import Foundation

/// A frame source that breaks: it delivers the first `failAfter` frames of another list and then throws.
/// `describe()` can be made to fail as well.
public struct FailingFrameSource: FrameSource {
    /// Thrown by default when no other error is supplied.
    public struct Failure: Error, Equatable, Sendable {
        public var framesDelivered: Int

        public init(framesDelivered: Int) {
            self.framesDelivered = framesDelivered
        }
    }

    public let videoFrames: [VideoFrame]
    public let description: FrameSourceDescription
    public let failAfter: Int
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

    public func describe() async throws -> FrameSourceDescription {
        if failsOnDescribe { throw error }
        return description
    }

    public func frames() -> AsyncThrowingStream<VideoFrame, any Error> {
        FrameStream.make(delivered, pacing: .immediate, failure: error)
    }
}
