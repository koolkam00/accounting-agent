import Core
import Foundation

/// Everything the live checks look at, sampled a few times per second while the runner sets up.
public struct LiveCheckInput: Sendable, Equatable {
    /// The latest pose of the person taken to be the runner; `nil` when nobody was found.
    public var pose: PoseFrame?
    /// Upright size of the live picture in pixels.
    public var frameSize: PixelSize
    /// Gravity (→ tilt and roll) and steadiness; `nil` before the first reading or with no motion sensor.
    public var motion: MotionSample?
    /// Frame rate the camera is set to.
    public var selectedFrameRate: Double?
    /// Current exposure duration (shutter), seconds.
    public var exposureDurationSeconds: Double?
    public var iso: Double?
    /// Number of people the pose detector found in the latest frame.
    public var peopleCount: Int
    public var freeDiskBytes: Int64?
    public var thermalState: CaptureThermalState?
    /// Horizontal field of view of the long side of the picture, degrees. Needed only to judge lens height.
    public var fieldOfViewDegrees: Double?
    public var view: CameraView
    public var environment: CaptureEnvironment
    /// Belt speed the runner typed in, m/s.
    public var treadmillSpeedMetersPerSecond: Double?
    /// Height the runner typed in, cm.
    public var runnerHeightCm: Double?

    public init(pose: PoseFrame? = nil, frameSize: PixelSize, motion: MotionSample? = nil, selectedFrameRate: Double? = nil,
                exposureDurationSeconds: Double? = nil, iso: Double? = nil, peopleCount: Int = 0, freeDiskBytes: Int64? = nil,
                thermalState: CaptureThermalState? = nil, fieldOfViewDegrees: Double? = nil, view: CameraView = .side,
                environment: CaptureEnvironment, treadmillSpeedMetersPerSecond: Double? = nil, runnerHeightCm: Double? = nil) {
        self.pose = pose
        self.frameSize = frameSize
        self.motion = motion
        self.selectedFrameRate = selectedFrameRate
        self.exposureDurationSeconds = exposureDurationSeconds
        self.iso = iso
        self.peopleCount = peopleCount
        self.freeDiskBytes = freeDiskBytes
        self.thermalState = thermalState
        self.fieldOfViewDegrees = fieldOfViewDegrees
        self.view = view
        self.environment = environment
        self.treadmillSpeedMetersPerSecond = treadmillSpeedMetersPerSecond
        self.runnerHeightCm = runnerHeightCm
    }

    /// The vertical used by the framing checks: measured gravity when there is one, otherwise image-down.
    public var gravityDown: Vector2 { motion?.gravityDown ?? .imageDown }
}
