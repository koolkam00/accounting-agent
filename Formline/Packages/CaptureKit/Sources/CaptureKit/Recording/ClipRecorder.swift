import Core
import Foundation

/// What to record and where.
public struct ClipRecordingRequest: Sendable, Equatable {
    /// File to write. The recorder creates it (and replaces a file already there).
    public var outputURL: URL
    public var nominalFPS: Double
    /// Upright picture size in pixels.
    public var size: PixelSize

    public init(outputURL: URL, nominalFPS: Double, size: PixelSize) {
        self.outputURL = outputURL
        self.nominalFPS = nominalFPS
        self.size = size
    }
}

/// A finished recording.
public struct RecordedClip: Sendable, Equatable {
    public var url: URL
    /// Frames written to the file.
    public var frameCount: Int
    /// Length of the clip, seconds.
    public var durationSeconds: TimeInterval
    /// Frames that arrived while recording but could not be written.
    public var droppedFrameCount: Int

    public init(url: URL, frameCount: Int, durationSeconds: TimeInterval, droppedFrameCount: Int = 0) {
        self.url = url
        self.frameCount = frameCount
        self.durationSeconds = durationSeconds
        self.droppedFrameCount = droppedFrameCount
    }
}

public enum ClipRecorderError: Error, Equatable, Sendable {
    /// `finish` or `append` without `begin`.
    case notRecording
    /// `begin` while a recording is in progress.
    case alreadyRecording
    /// The recording ended with no frame written.
    case nothingRecorded
    /// The file could not be written; the text is for logs.
    case writingFailed(String)
}

/// Writes the clip. On a device: `MovieClipRecorder` (video only). In the simulator: `SyntheticClipRecorder`.
///
/// A recorder never records sound: the protocol has no way to hand it any.
public protocol ClipRecorder: Sendable {
    /// Starts a recording. Throws `ClipRecorderError.alreadyRecording` when one is in progress.
    func begin(_ request: ClipRecordingRequest) async throws
    /// Called by the coordinator for every live frame while recording. A recorder that is fed by the camera
    /// directly (so that no frame at 240 fps waits on anything) ignores this.
    func append(_ frame: VideoFrame) async throws
    /// Finishes the file. Throws `ClipRecorderError.nothingRecorded` when no frame was written (the file is removed).
    func finish() async throws -> RecordedClip
    /// Stops and deletes whatever was written. Safe to call at any time.
    func discard() async
}
