import Core
import Foundation

/// Turns CoreMotion's device-frame gravity into the image-space vertical the analysis uses (spec §4.1: "the
/// vertical reference comes from the CoreMotion gravity vector recorded during capture, not the image axes").
///
/// **The mapping.** The back camera looks along the device's `−z` axis and does not mirror, so the picture plane
/// is the device's x–y plane as you see it on screen. Image space is upright pixels with `+x` right and `+y`
/// DOWN. For each capture orientation the screen's right and down directions are these device axes:
///
/// | orientation | screen right | screen down | image gravity `(gx, gy, ·)` ↦ |
/// |---|---|---|---|
/// | `portrait` | `+x` | `−y` | `( gx, −gy)` |
/// | `portraitUpsideDown` | `−x` | `+y` | `(−gx,  gy)` |
/// | `landscapeRight` (bottom edge on the right) | `−y` | `−x` | `(−gy, −gx)` |
/// | `landscapeLeft` (bottom edge on the left) | `+y` | `+x` | `( gy,  gx)` |
///
/// The result is normalised to a unit vector: `CaptureMetadata.gravityDown`. Held perfectly level in any of the
/// four orientations it is `(0, 1)`.
///
/// **Tilt** is the part of gravity along the lens axis: `asin(gz / |g|)`. With the lens level `gz = 0`; a phone
/// leaning back (lens looking up) has `gz > 0`.
///
/// A phone lying nearly flat has almost no gravity in the picture plane, so there is no image-space vertical to
/// report; `attitude` returns `nil` rather than a direction dominated by sensor noise.
public enum GravityMapper {
    /// Smallest in-plane share of gravity (0…1) for which an image-space direction is reported: below it the
    /// lens is within about 11.5° of straight up or down.
    public static let minimumInPlaneShare = 0.2

    /// Gravity projected onto the upright picture, NOT normalised (its length is the in-plane share of g).
    public static func imageProjection(of gravity: DeviceGravity, orientation: CaptureOrientation) -> Vector2 {
        switch orientation {
        case .portrait: Vector2(x: gravity.x, y: -gravity.y)
        case .portraitUpsideDown: Vector2(x: -gravity.x, y: gravity.y)
        case .landscapeRight: Vector2(x: -gravity.y, y: -gravity.x)
        case .landscapeLeft: Vector2(x: gravity.y, y: gravity.x)
        }
    }

    /// Image-space vertical, roll and tilt for a gravity reading. `nil` when gravity is zero or non-finite, or
    /// when the phone lies too flat for the picture to have a vertical (see `minimumInPlaneShare`).
    public static func attitude(for gravity: DeviceGravity, orientation: CaptureOrientation) -> DeviceAttitude? {
        let magnitude = gravity.magnitude
        guard magnitude.isFinite, magnitude > 0 else { return nil }
        let projection = imageProjection(of: gravity, orientation: orientation)
        guard projection.length / magnitude >= minimumInPlaneShare else { return nil }
        let down = projection.normalized
        return DeviceAttitude(gravityDown: down, rollDegrees: rollDegrees(gravityDown: down),
                              tiltDegrees: tiltDegrees(for: gravity) ?? 0)
    }

    /// Elevation of the lens axis above the horizon in degrees (negative = looking down). `nil` for a zero or
    /// non-finite reading. Unlike `attitude`, this is defined even when the phone lies flat (±90°).
    public static func tiltDegrees(for gravity: DeviceGravity) -> Double? {
        let magnitude = gravity.magnitude
        guard magnitude.isFinite, magnitude > 0 else { return nil }
        let share = min(1, max(-1, gravity.z / magnitude))
        return Angles.degrees(fromRadians: asin(share))
    }

    /// Roll of the picture for an image-space vertical: 0 for `(0, 1)`, positive when true down leans towards
    /// image-left. This is the same sign as the synthetic camera's roll (`gravityDown = (−sin r, cos r)`).
    public static func rollDegrees(gravityDown: Vector2) -> Double {
        Angles.degrees(fromRadians: atan2(-gravityDown.x, gravityDown.y))
    }
}
