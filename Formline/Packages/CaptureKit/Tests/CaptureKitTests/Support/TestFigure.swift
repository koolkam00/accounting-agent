import Core
import Foundation
@testable import CaptureKit

/// A hand-made upright figure with exactly the proportions `CaptureAnthropometry` assumes, so that a test can
/// place a check precisely on its threshold. Independent of the synthetic runner.
enum TestFigure {
    static let frame = PixelSize(width: 1920, height: 1080)

    /// - Parameters:
    ///   - bodyHeight: full standing height in pixels (ankle→nose is 0.94 of it).
    ///   - hip: where hipMid sits. Default: the picture centre, i.e. the lens is at hip height.
    ///   - yawDegrees: camera yaw; separates the two shoulders and the two hips sideways.
    ///   - facingRight: which way the nose points.
    static func standing(bodyHeight: Double, hip: Vector2? = nil, frame: PixelSize = TestFigure.frame, yawDegrees: Double = 0,
                         facingRight: Bool = true, confidence: Double = 0.9, index: Int = 0, timestamp: TimeInterval = 0) -> PoseFrame {
        let hip = hip ?? Vector2(x: frame.width / 2, y: frame.height / 2)
        let h = bodyHeight
        let facing: Double = facingRight ? 1 : -1
        let sine = sin(yawDegrees * Double.pi / 180)
        let shoulderHalf = CaptureAnthropometry.shoulderWidthShareOfHeight * h * sine / 2
        let hipHalf = CaptureAnthropometry.hipWidthShareOfHeight * h * sine / 2
        let ankleY = hip.y + 0.49 * h
        let noseY = ankleY - CaptureAnthropometry.ankleToNoseShareOfHeight * h
        let shoulderY = hip.y - CaptureAnthropometry.torsoShareOfHeight * h
        let kneeY = hip.y + 0.245 * h
        var joints: [JointName: Keypoint] = [:]
        func set(_ joint: JointName, _ x: Double, _ y: Double) { joints[joint] = Keypoint(x: x, y: y, confidence: confidence) }
        set(.nose, hip.x + facing * 0.05 * h, noseY)
        set(.leftEye, hip.x + facing * 0.04 * h, noseY - 0.02 * h)
        set(.rightEye, hip.x + facing * 0.04 * h, noseY - 0.02 * h)
        set(.leftEar, hip.x - facing * 0.03 * h, noseY - 0.01 * h)
        set(.rightEar, hip.x - facing * 0.03 * h, noseY - 0.01 * h)
        set(.neck, hip.x, shoulderY - 0.03 * h)
        set(.root, hip.x, hip.y)
        // The left side is the far side when facing right, and slides towards image-right with positive yaw.
        set(.leftShoulder, hip.x + shoulderHalf, shoulderY)
        set(.rightShoulder, hip.x - shoulderHalf, shoulderY)
        set(.leftElbow, hip.x + shoulderHalf, shoulderY + 0.18 * h)
        set(.rightElbow, hip.x - shoulderHalf, shoulderY + 0.18 * h)
        set(.leftWrist, hip.x + shoulderHalf, shoulderY + 0.32 * h)
        set(.rightWrist, hip.x - shoulderHalf, shoulderY + 0.32 * h)
        set(.leftHip, hip.x + hipHalf, hip.y)
        set(.rightHip, hip.x - hipHalf, hip.y)
        set(.leftKnee, hip.x + hipHalf, kneeY)
        set(.rightKnee, hip.x - hipHalf, kneeY)
        set(.leftAnkle, hip.x + hipHalf, ankleY)
        set(.rightAnkle, hip.x - hipHalf, ankleY)
        return PoseFrame(index: index, timestamp: timestamp, joints: joints)
    }

    /// A figure whose body height is `share` of the picture height.
    static func standing(heightShare share: Double, frame: PixelSize = TestFigure.frame, yawDegrees: Double = 0) -> PoseFrame {
        standing(bodyHeight: share * frame.height, frame: frame, yawDegrees: yawDegrees)
    }
}

extension LiveCheckInput {
    /// Everything as it should be: every applicable check passes.
    static func ideal(environment: CaptureEnvironment = .treadmill, pose: PoseFrame? = nil) -> LiveCheckInput {
        LiveCheckInput(
            pose: pose ?? TestFigure.standing(heightShare: environment == .treadmill ? 0.55 : 0.32),
            frameSize: TestFigure.frame, motion: .level(), selectedFrameRate: 240, exposureDurationSeconds: 1.0 / 1000, iso: 100,
            peopleCount: 1, freeDiskBytes: 32_000_000_000, thermalState: .nominal, fieldOfViewDegrees: 70, view: .side,
            environment: environment, treadmillSpeedMetersPerSecond: environment == .treadmill ? 3.3 : nil, runnerHeightCm: 175)
    }
}

extension Array where Element == LiveCheckResult {
    subscript(id: LiveCheckID) -> LiveCheckResult? { first { $0.id == id } }
}

extension LiveCheckEvaluator {
    /// State of one check for an input.
    func state(_ id: LiveCheckID, _ input: LiveCheckInput) -> LiveCheckState? {
        evaluate(input)[id]?.state
    }
}
