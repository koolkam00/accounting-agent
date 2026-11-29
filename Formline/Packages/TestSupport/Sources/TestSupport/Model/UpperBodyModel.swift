import Core
import Foundation

/// Trunk, head and arms on top of the pelvis.
struct UpperBodyModel: Sendable, Equatable {
    let dimensions: BodyDimensions
    let timing: GaitTiming
    /// Mean forward lean of the hipMid→shoulderMid line, radians (negative = backward).
    let trunkLean: Double
    /// Peak-to-peak oscillation of the lean at step frequency, radians. Most forward at mid-stance.
    let trunkLeanOscillation: Double
    /// Mean included elbow angle ∠(shoulder, elbow, wrist), radians, and its peak-to-peak range.
    let elbowAngle: Double
    let elbowAngleRange: Double
    /// Peak-to-peak swing of the upper arm about the shoulder, radians.
    let armSwing: Double

    /// The head pitches with the trunk, but less.
    static let headShareOfTrunkLean = 0.3
    /// Included elbow angle of an arm hanging at the side, radians.
    static let standingElbowAngle = 165.0 * Double.pi / 180
    /// Mean upper-arm angle from straight down (negative = behind the trunk line), radians.
    static let meanUpperArmAngle = -8.0 * Double.pi / 180

    func lean(at time: Double) -> Double {
        trunkLean + trunkLeanOscillation / 2 * cos(2 * Double.pi * (time - timing.midStanceReference) / timing.stepTime)
    }

    struct Pose: Sendable, Equatable {
        var shoulderMid: Vector2
        var neck: Vector2
        var nose: Vector2
        var eye: Vector2
        var ear: Vector2
        var leftArm: ArmPose
        var rightArm: ArmPose
    }

    func shoulderMid(pelvis: Vector2, at time: Double) -> Vector2 {
        let angle = lean(at: time)
        return Vector2(x: pelvis.x + dimensions.trunk * sin(angle), y: pelvis.y + dimensions.trunk * cos(angle))
    }

    func pose(pelvis: Vector2, at time: Double) -> Pose {
        var pose = Self.trunkAndHead(pelvis: pelvis, lean: lean(at: time), dimensions: dimensions)
        pose.leftArm = arm(.left, shoulder: pose.shoulderMid, at: time)
        pose.rightArm = arm(.right, shoulder: pose.shoulderMid, at: time)
        return pose
    }

    /// Trunk and head for a lean angle; both arms hang straight down until the caller replaces them.
    static func trunkAndHead(pelvis: Vector2, lean angle: Double, dimensions: BodyDimensions) -> Pose {
        let trunkDirection = Vector2(x: sin(angle), y: cos(angle))
        let shoulderMid = pelvis + trunkDirection * dimensions.trunk
        let neck = shoulderMid + trunkDirection * dimensions.neckBase
        let headPitch = headShareOfTrunkLean * angle
        let headForward = Vector2(x: cos(headPitch), y: -sin(headPitch))
        let headUp = Vector2(x: sin(headPitch), y: cos(headPitch))
        func headPoint(_ offset: Vector2) -> Vector2 { neck + headForward * offset.x + headUp * offset.y }
        let hanging = arm(shoulder: shoulderMid, upperAngle: 0, elbowIncluded: standingElbowAngle, dimensions: dimensions)
        return Pose(shoulderMid: shoulderMid, neck: neck, nose: headPoint(dimensions.noseOffset), eye: headPoint(dimensions.eyeOffset),
                    ear: headPoint(dimensions.earOffset), leftArm: hanging, rightArm: hanging)
    }

    /// Arms swing opposite to the legs: an arm is furthest forward when the OTHER side's foot touches down.
    func arm(_ side: BodySide, shoulder: Vector2, at time: Double) -> ArmPose {
        let oppositeContact = timing.initialContact(side.opposite, index: 0)
        let swingPhase = cos(2 * Double.pi * (time - oppositeContact) / timing.strideTime)
        let upperAngle = Self.meanUpperArmAngle + armSwing / 2 * swingPhase
        let included = min(175 * Double.pi / 180, max(20 * Double.pi / 180, elbowAngle - elbowAngleRange / 2 * swingPhase))
        return Self.arm(shoulder: shoulder, upperAngle: upperAngle, elbowIncluded: included, dimensions: dimensions)
    }

    /// - Parameters:
    ///   - upperAngle: upper arm from straight down, positive = forward.
    ///   - elbowIncluded: ∠(shoulder, elbow, wrist); π = straight. The forearm folds forward and up.
    static func arm(shoulder: Vector2, upperAngle: Double, elbowIncluded: Double, dimensions: BodyDimensions) -> ArmPose {
        let elbow = Vector2(x: shoulder.x + dimensions.upperArm * sin(upperAngle), y: shoulder.y - dimensions.upperArm * cos(upperAngle))
        let forearmAngle = upperAngle + (Double.pi - elbowIncluded)
        let wrist = Vector2(x: elbow.x + dimensions.forearm * sin(forearmAngle), y: elbow.y - dimensions.forearm * cos(forearmAngle))
        return ArmPose(shoulder: shoulder, elbow: elbow, wrist: wrist)
    }
}
