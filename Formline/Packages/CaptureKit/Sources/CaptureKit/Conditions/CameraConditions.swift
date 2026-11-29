import Foundation

/// What the camera and the phone report about themselves right now.
public struct CameraConditions: Sendable, Equatable {
    /// Frame rate the camera is set to.
    public var selectedFrameRate: Double?
    /// Current exposure duration, seconds.
    public var exposureDurationSeconds: Double?
    public var iso: Double?
    /// Space available for the clip, bytes.
    public var freeDiskBytes: Int64?
    public var thermalState: CaptureThermalState?
    /// Field of view across the long side of the picture, degrees.
    public var fieldOfViewDegrees: Double?

    public init(selectedFrameRate: Double? = nil, exposureDurationSeconds: Double? = nil, iso: Double? = nil,
                freeDiskBytes: Int64? = nil, thermalState: CaptureThermalState? = nil, fieldOfViewDegrees: Double? = nil) {
        self.selectedFrameRate = selectedFrameRate
        self.exposureDurationSeconds = exposureDurationSeconds
        self.iso = iso
        self.freeDiskBytes = freeDiskBytes
        self.thermalState = thermalState
        self.fieldOfViewDegrees = fieldOfViewDegrees
    }

    /// Good light, plenty of space, a cool phone, 240 fps: what the simulator reports.
    public static let ideal = CameraConditions(selectedFrameRate: 240, exposureDurationSeconds: 1.0 / 1000, iso: 100,
                                               freeDiskBytes: 64_000_000_000, thermalState: .nominal, fieldOfViewDegrees: 70)
}

/// Reads the camera's and the phone's current conditions. On a device: `CameraSession`. Otherwise: fixed values.
public protocol CameraConditionsProviding: Sendable {
    func currentConditions() async -> CameraConditions
}

/// Fixed conditions for the simulator and tests.
public struct FixedCameraConditions: CameraConditionsProviding, Equatable {
    public var conditions: CameraConditions

    public init(_ conditions: CameraConditions = .ideal) {
        self.conditions = conditions
    }

    public func currentConditions() async -> CameraConditions { conditions }
}
