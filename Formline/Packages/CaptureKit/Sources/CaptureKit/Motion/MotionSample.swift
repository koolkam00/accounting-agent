import Core
import Foundation

/// One reading of how the phone is held, already expressed for the upright picture.
public struct MotionSample: Sendable, Equatable {
    /// Seconds on the motion source's own clock.
    public var timestamp: TimeInterval
    /// Unit vector pointing at the ground in image space. `nil` when the phone lies too flat for the picture to
    /// have a vertical.
    public var gravityDown: Vector2?
    /// Roll of the picture in degrees (see `DeviceAttitude.rollDegrees`); `nil` together with `gravityDown`.
    public var rollDegrees: Double?
    /// Elevation of the lens axis in degrees: 0 = level, positive = looking up.
    public var tiltDegrees: Double
    /// 0…1 from `SteadinessTracker`.
    public var steadiness: Double

    public init(timestamp: TimeInterval, gravityDown: Vector2?, rollDegrees: Double?, tiltDegrees: Double, steadiness: Double) {
        self.timestamp = timestamp
        self.gravityDown = gravityDown
        self.rollDegrees = rollDegrees
        self.tiltDegrees = tiltDegrees
        self.steadiness = steadiness
    }

    /// Builds a sample from raw sensor values with the documented mapping (`GravityMapper`).
    public init(timestamp: TimeInterval, gravity: DeviceGravity, orientation: CaptureOrientation, steadiness: Double) {
        let attitude = GravityMapper.attitude(for: gravity, orientation: orientation)
        self.init(timestamp: timestamp, gravityDown: attitude?.gravityDown, rollDegrees: attitude?.rollDegrees,
                  tiltDegrees: attitude?.tiltDegrees ?? GravityMapper.tiltDegrees(for: gravity) ?? 0, steadiness: steadiness)
    }

    /// A phone standing perfectly level and still.
    public static func level(timestamp: TimeInterval = 0, steadiness: Double = 1) -> MotionSample {
        MotionSample(timestamp: timestamp, gravityDown: .imageDown, rollDegrees: 0, tiltDegrees: 0, steadiness: steadiness)
    }

    /// A phone whose picture is rolled by `rollDegrees` and whose lens is tilted by `tiltDegrees`.
    public static func held(rollDegrees: Double, tiltDegrees: Double = 0, steadiness: Double = 1, timestamp: TimeInterval = 0) -> MotionSample {
        let roll = Angles.radians(fromDegrees: rollDegrees)
        // "0 −" keeps a level phone at +0, not −0.
        return MotionSample(timestamp: timestamp, gravityDown: Vector2(x: 0 - sin(roll), y: cos(roll)), rollDegrees: rollDegrees,
                            tiltDegrees: tiltDegrees, steadiness: steadiness)
    }
}
