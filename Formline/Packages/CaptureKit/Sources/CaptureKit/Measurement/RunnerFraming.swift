import Core
import Foundation

/// Where one person sits in the picture: head, feet, apparent height. All "vertical" is along gravity.
struct RunnerFraming: Sendable, Equatable {
    /// The nose, or the centre of the other head joints when the nose is missing.
    var head: Vector2?
    /// The ankle furthest along gravity (the lower one).
    var feet: Vector2?
    /// Full body height in pixels: the nose→ankle extent along gravity ÷ 0.94.
    var bodyHeightPixels: Double?
    /// `bodyHeightPixels` ÷ the picture's extent along gravity.
    var heightShareOfFrame: Double?
    /// Estimated top of the head and bottom of the shoe.
    var headTop: Vector2?
    var soleBottom: Vector2?
    /// Extent of every confident joint along the image x-axis.
    var minX: Double?
    var maxX: Double?
    /// Number of joints at or above the confidence floor.
    var confidentJointCount: Int

    static let headJoints: [JointName] = [.nose, .leftEye, .rightEye, .leftEar, .rightEar]
    static let ankleJoints: [JointName] = [.leftAnkle, .rightAnkle]

    static func measure(pose: PoseFrame, frameSize: PixelSize, gravityDown: Vector2, minimumConfidence: Double) -> RunnerFraming {
        let down = gravityDown.length > 0 ? gravityDown.normalized : Vector2.imageDown
        func confident(_ joint: JointName) -> Vector2? {
            guard let keypoint = pose.joints[joint], keypoint.confidence >= minimumConfidence,
                  keypoint.x.isFinite, keypoint.y.isFinite else { return nil }
            return keypoint.position
        }
        var confidentCount = 0
        var minX: Double?
        var maxX: Double?
        for joint in JointName.allCases {
            guard let position = confident(joint) else { continue }
            confidentCount += 1
            minX = Swift.min(minX ?? position.x, position.x)
            maxX = Swift.max(maxX ?? position.x, position.x)
        }

        var head = confident(.nose)
        if head == nil {
            let others = headJoints.dropFirst().compactMap(confident)
            if !others.isEmpty { head = others.reduce(Vector2.zero, +) / Double(others.count) }
        }
        let feet = ankleJoints.compactMap(confident).max { $0.dot(down) < $1.dot(down) }

        var framing = RunnerFraming(head: head, feet: feet, bodyHeightPixels: nil, heightShareOfFrame: nil, headTop: nil,
                                    soleBottom: nil, minX: minX, maxX: maxX, confidentJointCount: confidentCount)
        guard let head, let feet else { return framing }
        let extent = (feet - head).dot(down)
        guard extent > 0 else { return framing }
        let bodyHeight = extent / CaptureAnthropometry.ankleToNoseShareOfHeight
        let frameExtent = abs(down.x) * frameSize.width + abs(down.y) * frameSize.height
        framing.bodyHeightPixels = bodyHeight
        framing.heightShareOfFrame = frameExtent > 0 ? bodyHeight / frameExtent : nil
        framing.headTop = head - down * (CaptureAnthropometry.headAllowanceShareOfHeight * bodyHeight)
        framing.soleBottom = feet + down * (CaptureAnthropometry.footAllowanceShareOfHeight * bodyHeight)
        return framing
    }
}
