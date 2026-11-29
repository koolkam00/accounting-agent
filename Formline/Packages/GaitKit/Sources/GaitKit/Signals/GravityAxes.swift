import Core
import Foundation

/// Gravity-aligned image axes. "Vertical" is along `capture.gravityDown`, "horizontal" is perpendicular to it
/// (spec §4.1: the vertical reference is the recorded gravity vector, not the image axes).
struct GravityAxes: Sendable, Equatable {
    /// Unit vector pointing at the ground.
    let down: Vector2
    /// Unit vector perpendicular to gravity, pointing towards image-right.
    let right: Vector2

    /// Falls back to the image axes when gravity is unusable (zero, non-finite, or lying along the image x-axis).
    init(gravityDown: Vector2) {
        if let right = Angles.forwardAxis(gravityDown: gravityDown, direction: .leftToRight) {
            down = gravityDown.normalized
            self.right = right
        } else {
            down = .imageDown
            right = Vector2(x: 1, y: 0)
        }
    }

    /// Coordinate along gravity: LARGER means LOWER (closer to the ground).
    func lowness(_ point: Vector2) -> Double { point.dot(down) }
    /// Horizontal coordinate, positive towards image-right.
    func across(_ point: Vector2) -> Double { point.dot(right) }
}
