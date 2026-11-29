import Core
import Foundation

/// Where the rigid foot is in the model frame (x forward, y up, metres).
struct FootPlacement: Sendable, Equatable {
    /// The sole's rearmost point: the ground contact point of a heel strike.
    var heelContact: Vector2
    /// The heel KEYPOINT. Equal to `heelContact` unless `heelKeypointLift` is set.
    var heel: Vector2
    var bigToe: Vector2
    var smallToe: Vector2
    var ankle: Vector2
    /// Sole pitch in radians: 0 = flat, positive = toe up (heel-first), negative = heel up.
    var pitch: Double
}

/// The foot as one rigid body: a sole line from heel to big toe with the ankle joint above it.
struct FootGeometry: Sendable, Equatable {
    enum Pivot: Sendable, Equatable {
        case heel
        case toe
    }

    /// Heel → big toe along the sole.
    let length: Double
    let ankleForward: Double
    let ankleHeight: Double
    let smallToeAlong: Double
    /// Height of the heel keypoint above the sole (0 = the keypoint is the contact point).
    let heelKeypointLift: Double

    /// Distance from the toe (pivot of the toe rocker) to the ankle joint.
    var toeToAnkle: Double {
        let dx = length - ankleForward
        return (dx * dx + ankleHeight * ankleHeight).squareRoot()
    }

    /// Direction (radians from +x) of the toe→ankle vector when the foot is flat.
    var flatToeToAnkleDirection: Double { atan2(ankleHeight, ankleForward - length) }

    private func rotate(_ x: Double, _ y: Double, by pitch: Double) -> Vector2 {
        let c = cos(pitch)
        let s = sin(pitch)
        return Vector2(x: x * c - y * s, y: x * s + y * c)
    }

    /// Foot with its heel contact point at `heel`, rotated by `pitch` about it.
    func placement(heelContact heel: Vector2, pitch: Double) -> FootPlacement {
        FootPlacement(
            heelContact: heel,
            heel: heel + rotate(0, heelKeypointLift, by: pitch),
            bigToe: heel + rotate(length, 0, by: pitch),
            smallToe: heel + rotate(smallToeAlong, 0, by: pitch),
            ankle: heel + rotate(ankleForward, ankleHeight, by: pitch),
            pitch: pitch
        )
    }

    /// Foot with its big toe at `toe`, rotated by `pitch` about it.
    func placement(toe: Vector2, pitch: Double) -> FootPlacement {
        placement(heelContact: toe - rotate(length, 0, by: pitch), pitch: pitch)
    }

    /// Foot hanging from the ankle joint with the given sole pitch.
    func placement(ankle: Vector2, pitch: Double) -> FootPlacement {
        placement(heelContact: ankle - rotate(ankleForward, ankleHeight, by: pitch), pitch: pitch)
    }

    /// Ankle position relative to a pivot, for a given pitch.
    func ankleOffset(from pivot: Pivot, pitch: Double) -> Vector2 {
        switch pivot {
        case .heel: rotate(ankleForward, ankleHeight, by: pitch)
        case .toe: rotate(ankleForward - length, ankleHeight, by: pitch)
        }
    }
}
