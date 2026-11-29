import Core
import Foundation

/// The rules of one capture: what is filmed and when the recording stops by itself.
public struct CaptureFlowConfiguration: Sendable, Equatable {
    /// Treadmill: recording stops by itself after this long (spec: "a ~10-second iPhone video").
    public static let defaultTreadmillDurationSeconds: TimeInterval = 10
    /// Outdoor: recording stops by itself after this many passes through the picture. Two passes, out and back,
    /// show both sides of the body and give enough near-side steps for the angle metrics.
    public static let defaultOutdoorPassTarget = 2
    /// Outdoor: recording stops by itself after this long, whatever was seen.
    public static let defaultOutdoorTimeLimitSeconds: TimeInterval = 60
    /// Treadmill: time between calibration and recording, for starting the belt and settling into the pace.
    public static let defaultTreadmillCountdownSeconds: TimeInterval = 20
    /// Outdoor: time between calibration and recording (the runner then walks out of the picture and runs back).
    public static let defaultOutdoorCountdownSeconds: TimeInterval = 5

    public var view: CameraView
    public var environment: CaptureEnvironment
    public var treadmillTargetDurationSeconds: TimeInterval
    public var outdoorPassTarget: Int
    public var outdoorTimeLimitSeconds: TimeInterval
    /// Seconds between becoming armed and the start of the recording.
    public var armedCountdownSeconds: TimeInterval

    public init(view: CameraView = .side, environment: CaptureEnvironment,
                treadmillTargetDurationSeconds: TimeInterval = CaptureFlowConfiguration.defaultTreadmillDurationSeconds,
                outdoorPassTarget: Int = CaptureFlowConfiguration.defaultOutdoorPassTarget,
                outdoorTimeLimitSeconds: TimeInterval = CaptureFlowConfiguration.defaultOutdoorTimeLimitSeconds,
                armedCountdownSeconds: TimeInterval? = nil) {
        self.view = view
        self.environment = environment
        self.treadmillTargetDurationSeconds = max(0, treadmillTargetDurationSeconds)
        self.outdoorPassTarget = max(1, outdoorPassTarget)
        self.outdoorTimeLimitSeconds = max(0, outdoorTimeLimitSeconds)
        let defaultCountdown = environment == .treadmill ? Self.defaultTreadmillCountdownSeconds : Self.defaultOutdoorCountdownSeconds
        self.armedCountdownSeconds = max(0, armedCountdownSeconds ?? defaultCountdown)
    }
}
