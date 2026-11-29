import Core
import Foundation

/// What the capture screen shows right now. Published by `CaptureCoordinator` whenever something changes.
public struct CaptureSnapshot: Sendable, Equatable {
    public var state: CaptureFlowState
    /// The latest verdict of every live check, in display order. Empty before the camera is live.
    public var checks: [LiveCheckResult]
    public var readiness: CaptureReadiness
    /// Whole seconds until recording starts; only while armed.
    public var countdownSeconds: Int?
    /// Seconds recorded so far (0 before recording).
    public var elapsedSeconds: TimeInterval
    /// Standing calibration progress, 0…1; only while calibrating.
    public var calibrationProgress: Double?
    /// Outdoor passes filmed so far.
    public var passesCompleted: Int

    public init(state: CaptureFlowState, checks: [LiveCheckResult] = [], readiness: CaptureReadiness = .notReady,
                countdownSeconds: Int? = nil, elapsedSeconds: TimeInterval = 0, calibrationProgress: Double? = nil, passesCompleted: Int = 0) {
        self.state = state
        self.checks = checks
        self.readiness = readiness
        self.countdownSeconds = countdownSeconds
        self.elapsedSeconds = elapsedSeconds
        self.calibrationProgress = calibrationProgress
        self.passesCompleted = passesCompleted
    }

    /// Before the capture starts.
    public static let initial = CaptureSnapshot(state: .setup)
}

/// The clip a capture ends with.
public struct CapturedClip: Sendable, Equatable {
    public var clipURL: URL
    public var metadata: CaptureMetadata
    public var stopReason: CaptureStopReason
    /// Frames written, and frames that arrived while recording but could not be written.
    public var frameCount: Int
    public var droppedFrameCount: Int

    public init(clipURL: URL, metadata: CaptureMetadata, stopReason: CaptureStopReason, frameCount: Int, droppedFrameCount: Int = 0) {
        self.clipURL = clipURL
        self.metadata = metadata
        self.stopReason = stopReason
        self.frameCount = frameCount
        self.droppedFrameCount = droppedFrameCount
    }
}

/// How a capture ended.
public enum CaptureOutcome: Sendable, Equatable {
    case captured(CapturedClip)
    case cancelled
    case failed(CaptureFailureReason)

    public var clip: CapturedClip? {
        if case .captured(let clip) = self { return clip }
        return nil
    }
}
