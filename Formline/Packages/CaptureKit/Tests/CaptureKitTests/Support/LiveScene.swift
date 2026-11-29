import Core
import Foundation
import TestSupport
@testable import CaptureKit

/// What the "camera" sees during a whole guided capture, built from a synthetic run: the runner stands still
/// for a while (the standing recording, repeated), then the running clip plays.
struct LiveScene {
    let run: SyntheticRun
    /// Number of live frames before the running clip starts.
    let standingFrameCount: Int
    let track: PoseTrack
    let totalFrameCount: Int

    init(run: SyntheticRun, standingSeconds: Double) {
        self.run = run
        let fps = run.track.nominalFPS
        standingFrameCount = Int((standingSeconds * fps).rounded())
        var frames: [PoseFrame] = []
        frames.reserveCapacity(standingFrameCount + run.track.frames.count)
        for index in 0..<standingFrameCount {
            let pose = run.standingFrames[index % run.standingFrames.count]
            frames.append(PoseFrame(index: index, timestamp: Double(index) / fps, joints: pose.joints))
        }
        for pose in run.track.frames {
            let index = standingFrameCount + pose.index
            frames.append(PoseFrame(index: index, timestamp: Double(index) / fps, joints: pose.joints))
        }
        track = PoseTrack(frames: frames, nominalFPS: fps, imageSize: run.track.imageSize, hasFootKeypoints: run.track.hasFootKeypoints, source: .synthetic)
        totalFrameCount = standingFrameCount + run.config.frameCount
    }

    /// Every frame index is delivered; frames with nobody in view carry an empty pose.
    var source: SyntheticFrameSource {
        SyntheticFrameSource(track: track, totalFrameCount: totalFrameCount)
    }

    var videoFrames: [VideoFrame] {
        var poses: [Int: PoseFrame] = [:]
        for pose in track.frames { poses[pose.index] = pose }
        let fps = track.nominalFPS
        return (0..<totalFrameCount).map { index in
            let pose = poses[index] ?? PoseFrame(index: index, timestamp: Double(index) / fps, joints: [:])
            return VideoFrame(index: index, timestamp: Double(index) / fps, size: track.imageSize, payload: .syntheticPose(pose))
        }
    }

    var description: FrameSourceDescription {
        FrameSourceDescription(nominalFPS: track.nominalFPS, size: track.imageSize, durationSeconds: nil, isLive: true)
    }
}

/// A frame source that calls back before delivering each frame, so a test can act at an exact moment of a
/// capture (press a button, pull the plug) without any timing.
struct HookedFrameSource: FrameSource {
    let videoFrames: [VideoFrame]
    let description: FrameSourceDescription
    let describeError: (any Error & Sendable)?
    let hook: @Sendable (VideoFrame) async -> Void

    init(scene: LiveScene, describeError: (any Error & Sendable)? = nil, hook: @escaping @Sendable (VideoFrame) async -> Void = { _ in }) {
        videoFrames = scene.videoFrames
        description = scene.description
        self.describeError = describeError
        self.hook = hook
    }

    func describe() async throws -> FrameSourceDescription {
        if let describeError { throw describeError }
        return description
    }

    func frames() -> AsyncThrowingStream<VideoFrame, any Error> {
        let cursor = Cursor(frames: videoFrames)
        let hook = hook
        return AsyncThrowingStream(unfolding: {
            guard let frame = await cursor.next() else { return nil }
            await hook(frame)
            return frame
        })
    }

    private actor Cursor {
        private let frames: [VideoFrame]
        private var position = 0

        init(frames: [VideoFrame]) {
            self.frames = frames
        }

        func next() -> VideoFrame? {
            guard position < frames.count else { return nil }
            defer { position += 1 }
            return frames[position]
        }
    }
}

/// A live picture in which nothing ever arrives.
struct SilentFrameSource: FrameSource {
    func describe() async throws -> FrameSourceDescription {
        FrameSourceDescription(nominalFPS: 240, size: PixelSize(width: 1920, height: 1080), durationSeconds: nil, isLive: true)
    }

    func frames() -> AsyncThrowingStream<VideoFrame, any Error> {
        AsyncThrowingStream { _ in }
    }
}

/// A recorder that cannot start, or cannot finish.
actor BrokenRecorder: ClipRecorder {
    enum Fault: Sendable { case begin, finish }

    struct Broken: Error {}

    let fault: Fault
    private(set) var appended = 0
    private(set) var discardCount = 0

    init(_ fault: Fault) {
        self.fault = fault
    }

    func begin(_ request: ClipRecordingRequest) async throws {
        if fault == .begin { throw Broken() }
    }

    func append(_ frame: VideoFrame) async throws {
        appended += 1
    }

    func finish() async throws -> RecordedClip {
        throw Broken()
    }

    func discard() async {
        discardCount += 1
    }
}

/// A box a `@Sendable` hook can write to.
actor Recorded<Value: Sendable> {
    private(set) var values: [Value] = []

    func add(_ value: Value) {
        values.append(value)
    }
}
