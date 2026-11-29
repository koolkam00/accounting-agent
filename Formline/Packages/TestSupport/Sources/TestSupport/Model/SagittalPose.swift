import Core
import Foundation

/// One leg in the model frame (x forward, y up, metres).
struct LegPose: Sendable, Equatable {
    var hip: Vector2
    var knee: Vector2
    var foot: FootPlacement
    /// The planted point while the foot is on the ground; `nil` during swing.
    var contactPoint: Vector2?

    var ankle: Vector2 { foot.ankle }
    var isOnGround: Bool { contactPoint != nil }
}

struct ArmPose: Sendable, Equatable {
    var shoulder: Vector2
    var elbow: Vector2
    var wrist: Vector2
}

/// The whole figure in the sagittal plane. Left and right joints share the plane; their lateral offsets are added
/// by the camera projection.
struct SagittalPose: Sendable, Equatable {
    var time: Double
    /// hipMid.
    var pelvis: Vector2
    var shoulderMid: Vector2
    var neck: Vector2
    var nose: Vector2
    var eye: Vector2
    var ear: Vector2
    var leftLeg: LegPose
    var rightLeg: LegPose
    var leftArm: ArmPose
    var rightArm: ArmPose

    func leg(_ side: BodySide) -> LegPose { side == .left ? leftLeg : rightLeg }
    func arm(_ side: BodySide) -> ArmPose { side == .left ? leftArm : rightArm }
}

/// A named joint in the model frame plus its lateral offset from the mid-sagittal plane
/// (metres, positive towards the runner's LEFT).
struct ModelJoint: Sendable, Equatable {
    var name: JointName
    var position: Vector2
    var lateral: Double
}

extension SagittalPose {
    /// Every keypoint of the figure. `includeFoot` adds the six FootPose joints.
    func joints(dimensions: BodyDimensions, includeFoot: Bool) -> [ModelJoint] {
        var result: [ModelJoint] = []
        result.reserveCapacity(25)
        result.append(ModelJoint(name: .nose, position: nose, lateral: 0))
        result.append(ModelJoint(name: .neck, position: neck, lateral: 0))
        result.append(ModelJoint(name: .root, position: pelvis, lateral: 0))
        for side in BodySide.allCases {
            let sign: Double = side == .left ? 1 : -1
            let leg = leg(side)
            let arm = arm(side)
            result.append(ModelJoint(name: side == .left ? .leftEye : .rightEye, position: eye, lateral: sign * dimensions.eyeHalfSeparation))
            result.append(ModelJoint(name: side == .left ? .leftEar : .rightEar, position: ear, lateral: sign * dimensions.earHalfSeparation))
            result.append(ModelJoint(name: .shoulder(side), position: arm.shoulder, lateral: sign * dimensions.shoulderHalfWidth))
            result.append(ModelJoint(name: .elbow(side), position: arm.elbow, lateral: sign * dimensions.shoulderHalfWidth))
            result.append(ModelJoint(name: .wrist(side), position: arm.wrist, lateral: sign * dimensions.shoulderHalfWidth))
            result.append(ModelJoint(name: .hip(side), position: leg.hip, lateral: sign * dimensions.hipHalfWidth))
            result.append(ModelJoint(name: .knee(side), position: leg.knee, lateral: sign * dimensions.hipHalfWidth))
            result.append(ModelJoint(name: .ankle(side), position: leg.ankle, lateral: sign * dimensions.hipHalfWidth))
            if includeFoot {
                result.append(ModelJoint(name: .heel(side), position: leg.foot.heel, lateral: sign * dimensions.hipHalfWidth))
                result.append(ModelJoint(name: .bigToe(side), position: leg.foot.bigToe,
                                         lateral: sign * (dimensions.hipHalfWidth - dimensions.footHalfWidth)))
                result.append(ModelJoint(name: .smallToe(side), position: leg.foot.smallToe,
                                         lateral: sign * (dimensions.hipHalfWidth + dimensions.footHalfWidth)))
            }
        }
        return result
    }
}
