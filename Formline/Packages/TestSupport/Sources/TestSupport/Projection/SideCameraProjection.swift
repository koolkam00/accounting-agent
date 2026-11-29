import Core
import Foundation

/// Orthographic side-view camera: model metres → upright image pixels (origin top-left, +x right, +y DOWN).
///
/// Order of operations, as the configuration documents it:
/// 1. scale by `pixelsPerMeter` and flip y (up in the world is a smaller y in the image);
/// 2. yaw: `u = centre + ppm·(groundX·cos(yaw) + depth·sin(yaw))`, so along-travel distances shrink by cos(yaw)
///    and joints that are further from the camera slide sideways;
/// 3. roll: rotate about the image centre; `gravityDown` is the image-down vector rotated by the same angle.
struct SideCameraProjection: Sendable, Equatable {
    let imageSize: PixelSize
    let pixelsPerMeter: Double
    /// Image row of the ground under the image centre, before roll.
    let groundRow: Double
    let cosYaw: Double
    let sinYaw: Double
    let cosRoll: Double
    let sinRoll: Double

    init(imageSize: PixelSize, pixelsPerMeter: Double, runnerHeight: Double, yawDegrees: Double, rollDegrees: Double) {
        self.imageSize = imageSize
        self.pixelsPerMeter = pixelsPerMeter
        // The runner's mid-height sits on the horizontal centre line of the image.
        groundRow = imageSize.height / 2 + runnerHeight / 2 * pixelsPerMeter
        let yaw = yawDegrees * Double.pi / 180
        let roll = rollDegrees * Double.pi / 180
        cosYaw = cos(yaw)
        sinYaw = sin(yaw)
        cosRoll = cos(roll)
        sinRoll = sin(roll)
    }

    /// Unit vector pointing at the ground in image space.
    var gravityDown: Vector2 { Vector2(x: 0 - sinRoll, y: cosRoll) }      // "0 −" keeps a level camera at +0, not −0

    /// - Parameters:
    ///   - groundX: metres along the ground, positive towards image-right, 0 at the image centre.
    ///   - up: metres above the ground.
    ///   - depth: metres away from the runner's mid-plane, positive = further from the camera.
    func pixel(groundX: Double, up: Double, depth: Double) -> Vector2 {
        let dx = pixelsPerMeter * (groundX * cosYaw + depth * sinYaw)
        let dy = groundRow - pixelsPerMeter * up - imageSize.height / 2
        return Vector2(x: imageSize.width / 2 + dx * cosRoll - dy * sinRoll,
                       y: imageSize.height / 2 + dx * sinRoll + dy * cosRoll)
    }

    func contains(_ point: Vector2) -> Bool {
        point.x >= 0 && point.x <= imageSize.width && point.y >= 0 && point.y <= imageSize.height
    }
}

/// One pass of the runner through the frame: where the model's forward axis lands on the ground under the camera.
struct PassPlacement: Sendable, Equatable {
    enum Motion: Sendable, Equatable {
        /// Treadmill: the pelvis stays over the image centre; the ground (belt) slides backward at `speed`.
        case treadmill(speed: Double)
        /// Overground: the pelvis is over the image centre at `centreTime`.
        case overground(speed: Double, centreTime: Double)
    }

    let direction: TravelDirection
    let motion: Motion

    /// The body side facing the camera: running towards image-right shows the runner's right side.
    var nearSide: BodySide { direction == .leftToRight ? .right : .left }

    /// Ground coordinate (metres, + = image-right) of a model-frame forward coordinate at a time.
    func groundX(forward: Double, at time: Double) -> Double {
        switch motion {
        case .treadmill(let speed): direction.sign * (forward - speed * time)
        case .overground(let speed, let centreTime): direction.sign * (forward - speed * centreTime)
        }
    }

    /// Depth of a joint from its lateral offset (positive = runner's left).
    func depth(lateral: Double) -> Double {
        nearSide == .left ? -lateral : lateral
    }

    func pixel(_ joint: ModelJoint, at time: Double, projection: SideCameraProjection) -> Vector2 {
        projection.pixel(groundX: groundX(forward: joint.position.x, at: time), up: joint.position.y, depth: depth(lateral: joint.lateral))
    }
}
