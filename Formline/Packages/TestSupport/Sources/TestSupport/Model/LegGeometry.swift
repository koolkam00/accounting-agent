import Core
import Foundation

/// Two-link (thigh + shank) relations between the hip→ankle "reach" and the joint angles.
///
/// Model frame: x forward (direction of travel), y up, metres. Angles are radians here; degrees appear only in
/// the configuration and in the ground-truth definitions.
struct LegGeometry: Sendable, Equatable {
    let thigh: Double
    let shank: Double

    /// Hip→ankle distance with a straight knee.
    var maxReach: Double { thigh + shank }

    /// Hip→ankle distance for a knee flexion angle (0 = straight).
    func reach(kneeFlexion: Double) -> Double {
        (thigh * thigh + shank * shank + 2 * thigh * shank * cos(kneeFlexion)).squareRoot()
    }

    /// Knee flexion (0 = straight) for a hip→ankle distance. Clamped to the physically possible range.
    func kneeFlexion(reach: Double) -> Double {
        let cosine = (reach * reach - thigh * thigh - shank * shank) / (2 * thigh * shank)
        return acos(min(1, max(-1, cosine)))
    }

    /// d(reach)/d(kneeFlexion).
    func reachRate(kneeFlexion: Double) -> Double {
        -thigh * shank * sin(kneeFlexion) / reach(kneeFlexion: kneeFlexion)
    }

    /// Angle at the hip between the hip→ankle line and the thigh.
    func hipInteriorAngle(reach: Double) -> Double {
        let cosine = (thigh * thigh + reach * reach - shank * shank) / (2 * thigh * reach)
        return acos(min(1, max(-1, cosine)))
    }

    /// Angle at the ankle between the ankle→hip line and the shank.
    func ankleInteriorAngle(reach: Double) -> Double {
        let cosine = (shank * shank + reach * reach - thigh * thigh) / (2 * shank * reach)
        return acos(min(1, max(-1, cosine)))
    }

    /// Two-link inverse kinematics. The knee always bends FORWARD (towards +x), as a human knee does.
    func knee(hip: Vector2, ankle: Vector2) -> Vector2 {
        let offset = ankle - hip
        let reach = max(offset.length, 1e-9)
        let legAngle = atan2(offset.x, -offset.y)            // 0 = ankle straight below the hip, + = ahead
        let thighAngle = legAngle + hipInteriorAngle(reach: min(reach, maxReach))
        return Vector2(x: hip.x + thigh * sin(thighAngle), y: hip.y - thigh * cos(thighAngle))
    }

    /// Polar coordinates of the ankle about the hip: `reach` and the angle of the hip→ankle line from straight
    /// down (positive = ankle ahead of the hip).
    static func polar(hip: Vector2, ankle: Vector2) -> (reach: Double, angle: Double) {
        let offset = ankle - hip
        return (offset.length, atan2(offset.x, -offset.y))
    }

    static func ankle(hip: Vector2, reach: Double, angle: Double) -> Vector2 {
        Vector2(x: hip.x + reach * sin(angle), y: hip.y - reach * cos(angle))
    }

    /// Signed shank angle from vertical, positive when the ankle is ahead of the knee (the S3 sign).
    static func shankAngle(knee: Vector2, ankle: Vector2) -> Double {
        atan2(ankle.x - knee.x, knee.y - ankle.y)
    }
}
