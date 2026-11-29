import Core
import Foundation

/// How a movie's stored frames must be turned to be seen upright, read off the track's display transform.
///
/// A movie file stores frames as the sensor delivered them and a 2 × 2 matrix `(a, b, c, d)` saying how to show
/// them: a point `(x, y)` is shown at `(a·x + c·y, b·x + d·y)`, in a frame whose y-axis points DOWN. A clip
/// filmed in portrait with the back camera carries `(0, 1, −1, 0)`: the x-axis is sent to +y, a quarter turn
/// clockwise on screen.
public enum MovieOrientation: Int, Sendable, CaseIterable, Equatable {
    /// Stored upright: `(1, 0, 0, 1)`.
    case upright = 0
    /// Turn a quarter clockwise to see it upright: `(0, 1, −1, 0)`.
    case quarterTurnClockwise = 1
    /// Turn it half way round: `(−1, 0, 0, −1)`.
    case halfTurn = 2
    /// Turn a quarter counter-clockwise: `(0, −1, 1, 0)`.
    case quarterTurnCounterClockwise = 3

    /// The orientation for a display matrix. Anything that is not one of the four pure rotations (a mirrored or
    /// skewed track) is treated as upright: such a clip did not come from the back camera.
    public init(a: Double, b: Double, c: Double, d: Double) {
        switch (a.rounded(), b.rounded(), c.rounded(), d.rounded()) {
        case (0, 1, -1, 0): self = .quarterTurnClockwise
        case (-1, 0, 0, -1): self = .halfTurn
        case (0, -1, 1, 0): self = .quarterTurnCounterClockwise
        default: self = .upright
        }
    }

    /// True when width and height swap places.
    public var swapsDimensions: Bool {
        self == .quarterTurnClockwise || self == .quarterTurnCounterClockwise
    }

    /// The size of the upright picture for frames stored at `storedSize`.
    public func uprightSize(forStored storedSize: PixelSize) -> PixelSize {
        swapsDimensions ? PixelSize(width: storedSize.height, height: storedSize.width) : storedSize
    }
}
