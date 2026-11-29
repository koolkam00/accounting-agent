import Core
import Foundation

/// The simulator's recorder: collects the synthetic poses carried by the live frames and writes them as a
/// `*.formlineclip.json` file (`PoseClipFile`), which `TestSupport.SyntheticClipFrameSource` replays.
///
/// The recorded track starts at frame 0 and time 0 whatever the live picture's numbering was ("seconds from clip
/// start"). Frames with nobody in view are counted but, as in every `PoseTrack`, not stored. Frames with an
/// image payload carry nothing this recorder can write and are counted only.
public actor SyntheticClipRecorder: ClipRecorder {
    private var request: ClipRecordingRequest?
    private var poses: [PoseFrame] = []
    private var firstFrame: (index: Int, timestamp: TimeInterval)?
    private var lastTimestamp: TimeInterval = 0
    private var frameCount = 0
    /// URLs of the clips finished so far, oldest first.
    public private(set) var finishedClips: [RecordedClip] = []
    public private(set) var discardCount = 0

    public init() {}

    public var isRecording: Bool { request != nil }

    public func begin(_ request: ClipRecordingRequest) async throws {
        guard self.request == nil else { throw ClipRecorderError.alreadyRecording }
        self.request = request
        poses = []
        firstFrame = nil
        lastTimestamp = 0
        frameCount = 0
    }

    public func append(_ frame: VideoFrame) async throws {
        guard request != nil else { throw ClipRecorderError.notRecording }
        let origin = firstFrame ?? (frame.index, frame.timestamp)
        firstFrame = origin
        frameCount += 1
        lastTimestamp = frame.timestamp - origin.timestamp
        guard case .syntheticPose(let pose) = frame.payload, !pose.joints.isEmpty else { return }
        poses.append(PoseFrame(index: frame.index - origin.index, timestamp: frame.timestamp - origin.timestamp, joints: pose.joints))
    }

    public func finish() async throws -> RecordedClip {
        guard let request else { throw ClipRecorderError.notRecording }
        self.request = nil
        guard frameCount > 0 else { throw ClipRecorderError.nothingRecorded }
        let hasFootKeypoints = poses.contains { pose in pose.joints.keys.contains { $0.isFootModelJoint } }
        let track = PoseTrack(frames: poses, nominalFPS: request.nominalFPS, imageSize: request.size,
                              hasFootKeypoints: hasFootKeypoints, source: .synthetic)
        do {
            try PoseClipFile(track: track).write(to: request.outputURL)
        } catch {
            throw ClipRecorderError.writingFailed(String(describing: error))
        }
        let frameInterval = request.nominalFPS > 0 ? 1 / request.nominalFPS : 0
        let clip = RecordedClip(url: request.outputURL, frameCount: frameCount, durationSeconds: lastTimestamp + frameInterval)
        finishedClips.append(clip)
        poses = []
        return clip
    }

    public func discard() async {
        discardCount += 1
        if let request {
            try? FileManager.default.removeItem(at: request.outputURL)
        }
        request = nil
        poses = []
        firstFrame = nil
        frameCount = 0
    }
}
