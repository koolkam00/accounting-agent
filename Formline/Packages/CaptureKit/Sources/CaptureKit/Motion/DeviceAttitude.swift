import Core
import Foundation

/// How the phone is held relative to gravity, expressed for the upright picture it records.
public struct DeviceAttitude: Sendable, Equatable {
    /// Unit vector pointing at the ground in upright image space (+x right, +y down); see `GravityMapper`.
    public var gravityDown: Vector2
    /// Rotation of the picture about the lens axis, degrees; 0 when image-down is true down.
    /// Signed like `Angles.signedAngle(from: .imageDown, to: gravityDown)`: positive when true down leans
    /// towards image-LEFT, i.e. the scene looks turned clockwise on screen.
    public var rollDegrees: Double
    /// Elevation of the lens axis, degrees: 0 = looking at the horizon, positive = looking up, negative = down.
    public var tiltDegrees: Double

    public init(gravityDown: Vector2, rollDegrees: Double, tiltDegrees: Double) {
        self.gravityDown = gravityDown
        self.rollDegrees = rollDegrees
        self.tiltDegrees = tiltDegrees
    }
}
