import Core
import Foundation

/// Everything that defines one guided capture.
public struct CaptureRequest: Sendable, Equatable {
    /// Becomes `CaptureMetadata.id`.
    public var clipID: UUID
    /// View, environment and the auto-stop rules.
    public var flow: CaptureFlowConfiguration
    /// The runner's profile; the height gate reads `heightCm`.
    public var profile: RunnerProfile
    /// Belt speed the runner entered, m/s (treadmill only).
    public var treadmillBeltSpeedMetersPerSecond: Double?
    /// Where the clip is written.
    public var outputURL: URL
    /// How the phone is propped up.
    public var orientation: CaptureOrientation
    public var fatigueState: FatigueState
    public var shoeID: UUID?
    /// Hardware model for the fingerprint, e.g. "iPhone17,1".
    public var deviceModel: String?

    public init(clipID: UUID = UUID(), flow: CaptureFlowConfiguration, profile: RunnerProfile,
                treadmillBeltSpeedMetersPerSecond: Double? = nil, outputURL: URL, orientation: CaptureOrientation = .landscapeRight,
                fatigueState: FatigueState = .unspecified, shoeID: UUID? = nil, deviceModel: String? = nil) {
        self.clipID = clipID
        self.flow = flow
        self.profile = profile
        self.treadmillBeltSpeedMetersPerSecond = treadmillBeltSpeedMetersPerSecond
        self.outputURL = outputURL
        self.orientation = orientation
        self.fatigueState = fatigueState
        self.shoeID = shoeID
        self.deviceModel = deviceModel
    }

    public var view: CameraView { flow.view }
    public var environment: CaptureEnvironment { flow.environment }
}
