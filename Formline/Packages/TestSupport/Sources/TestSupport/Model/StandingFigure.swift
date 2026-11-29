import Core
import Foundation

/// The runner standing still for the calibration step: legs straight, feet flat and together, trunk and head
/// upright, arms hanging. The pelvis is directly above the ankles at x = 0.
enum StandingFigure {
    static func pose(dimensions: BodyDimensions, foot: FootGeometry) -> SagittalPose {
        let hip = Vector2(x: 0, y: dimensions.legLength)
        let knee = Vector2(x: 0, y: dimensions.shank + dimensions.ankleHeight)
        let ankle = Vector2(x: 0, y: dimensions.ankleHeight)
        let placement = foot.placement(ankle: ankle, pitch: 0)
        let leg = LegPose(hip: hip, knee: knee, foot: placement, contactPoint: placement.heelContact)
        let upper = UpperBodyModel.trunkAndHead(pelvis: hip, lean: 0, dimensions: dimensions)
        return SagittalPose(time: 0, pelvis: hip, shoulderMid: upper.shoulderMid, neck: upper.neck, nose: upper.nose, eye: upper.eye,
                            ear: upper.ear, leftLeg: leg, rightLeg: leg, leftArm: upper.leftArm, rightArm: upper.rightArm)
    }
}
