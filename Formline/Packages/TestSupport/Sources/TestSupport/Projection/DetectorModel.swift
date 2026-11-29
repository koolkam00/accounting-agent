import Core
import Foundation

/// What a pose detector would report for the noise-free figure: per-joint confidence (near side high, far side
/// lower, dipping while a far limb passes behind a near limb), then seeded noise and dropouts.
struct DetectorModel: Sendable, Equatable {
    let nearConfidence: Double
    let farConfidence: Double
    let occlusionDipDepth: Double
    let occlusionRadius: Double
    let keypointNoisePixels: Double
    let farSideNoiseMultiplier: Double
    let confidenceJitter: Double
    let jointDropoutProbability: Double

    /// Half-thickness of the trunk used when a far arm passes behind it, metres.
    static let trunkRadius = 0.11

    init(config: SyntheticRunnerConfig) {
        nearConfidence = config.nearConfidence
        farConfidence = config.farConfidence
        occlusionDipDepth = config.occlusionDipDepth
        occlusionRadius = config.occlusionRadiusMeters
        keypointNoisePixels = config.keypointNoisePixels
        farSideNoiseMultiplier = config.farSideNoiseMultiplier
        confidenceJitter = config.confidenceJitter
        jointDropoutProbability = config.jointDropoutProbability
    }

    // MARK: Deterministic confidence

    /// Confidence of one joint before jitter. Mid-line joints count as near.
    func confidence(of joint: ModelJoint, in pose: SagittalPose, nearSide: BodySide) -> Double {
        guard let side = joint.name.side, side != nearSide else { return nearConfidence }
        guard occlusionDipDepth > 0, occlusionRadius > 0 else { return farConfidence }
        let near = pose.leg(nearSide)
        let nearArm = pose.arm(nearSide)
        var cover = 0.0
        switch joint.name {
        case .leftKnee, .rightKnee, .leftAnkle, .rightAnkle, .leftHeel, .rightHeel, .leftBigToe, .rightBigToe, .leftSmallToe, .rightSmallToe:
            cover = max(Self.cover(joint.position, near.hip, near.knee, radius: occlusionRadius),
                        Self.cover(joint.position, near.knee, near.ankle, radius: occlusionRadius),
                        Self.cover(joint.position, near.foot.heel, near.foot.bigToe, radius: occlusionRadius))
        case .leftElbow, .rightElbow, .leftWrist, .rightWrist:
            cover = max(Self.cover(joint.position, pose.pelvis, pose.shoulderMid, radius: Self.trunkRadius + occlusionRadius),
                        Self.cover(joint.position, nearArm.shoulder, nearArm.elbow, radius: occlusionRadius),
                        Self.cover(joint.position, nearArm.elbow, nearArm.wrist, radius: occlusionRadius))
        default:
            cover = 0
        }
        return farConfidence * (1 - occlusionDipDepth * cover)
    }

    /// 1 when `point` lies on the segment a–b, fading smoothly to 0 at `radius` from it.
    static func cover(_ point: Vector2, _ a: Vector2, _ b: Vector2, radius: Double) -> Double {
        let segment = b - a
        let lengthSquared = segment.dot(segment)
        let t = lengthSquared > 0 ? min(1, max(0, (point - a).dot(segment) / lengthSquared)) : 0
        let distance = point.distance(to: a + segment * t)
        guard distance < radius else { return 0 }
        let x = distance / radius
        let falloff = 1 - x * x
        return falloff * falloff
    }

    // MARK: Seeded degradation

    /// Applies dropout, position noise and confidence jitter to one clean keypoint.
    /// Draws happen in a fixed order (dropout, x, y, confidence) and only for effects that are switched on, so a
    /// configuration always produces the same stream. Returns `nil` when the joint is dropped.
    func degrade(_ clean: Keypoint, isFarSide: Bool, using generator: inout SeededGenerator) -> Keypoint? {
        if jointDropoutProbability > 0, generator.nextUniform() < jointDropoutProbability { return nil }
        var result = clean
        if keypointNoisePixels > 0 {
            let sigma = keypointNoisePixels * (isFarSide ? farSideNoiseMultiplier : 1)
            result.x += generator.nextGaussian(mean: 0, standardDeviation: sigma)
            result.y += generator.nextGaussian(mean: 0, standardDeviation: sigma)
        }
        if confidenceJitter > 0 {
            result.confidence = min(1, max(0, result.confidence + generator.nextGaussian(mean: 0, standardDeviation: confidenceJitter)))
        }
        return result
    }
}
