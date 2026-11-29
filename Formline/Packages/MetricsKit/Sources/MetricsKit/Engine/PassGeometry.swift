import Core
import Foundation

/// The reference axes of one pass of the runner through the frame.
///
/// "Vertical" is along `CaptureMetadata.gravityDown`; "forward" is perpendicular to gravity, signed by the pass's
/// travel direction. The raw image axes are never used: a tilted phone must not tilt the measurement.
struct PassGeometry: Sendable, Equatable {
    let pass: RunPass
    /// Unit vector pointing at the ground, image space.
    let down: Vector2
    /// Unit vector along the direction of travel, image space.
    let forward: Vector2

    /// `nil` when gravity is unusable (zero, non-finite, or lying along the image x-axis).
    init?(pass: RunPass, gravityDown: Vector2) {
        guard let forward = Angles.forwardAxis(gravityDown: gravityDown, direction: pass.direction) else { return nil }
        self.pass = pass
        self.down = gravityDown.normalized
        self.forward = forward
    }

    var index: Int { pass.index }
    var nearSide: BodySide? { pass.nearSide }

    /// Position along travel, pixels (larger = further forward).
    func along(_ point: Vector2) -> Double { point.dot(forward) }

    /// Height, pixels (larger = higher above the ground).
    func height(_ point: Vector2) -> Double { 0 - point.dot(down) }

    /// Frame positions of this pass that exist in a track of `count` frames.
    func frames(in count: Int) -> ClosedRange<Int>? {
        let lower = max(0, pass.firstFrameIndex)
        let upper = min(count - 1, pass.lastFrameIndex)
        return lower <= upper ? lower...upper : nil
    }
}
