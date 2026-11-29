import Foundation

/// Gravity as CoreMotion reports it (`CMDeviceMotion.gravity`): in units of g, in the DEVICE reference frame.
///
/// Device frame, phone held upright in portrait with the screen towards you:
/// `+x` points to the right edge, `+y` to the top edge, `+z` out of the screen towards you.
/// So an upright portrait phone reads `(0, −1, 0)` and a phone lying screen-up on a table reads `(0, 0, −1)`.
public struct DeviceGravity: Sendable, Equatable, Hashable, Codable {
    public var x: Double
    public var y: Double
    public var z: Double

    public init(x: Double, y: Double, z: Double) {
        self.x = x
        self.y = y
        self.z = z
    }

    /// Length of the vector; 1 g for a phone at rest.
    public var magnitude: Double { (x * x + y * y + z * z).squareRoot() }

    /// Upright in portrait, lens level with the horizon.
    public static let uprightPortrait = DeviceGravity(x: 0, y: -1, z: 0)
}
