import Core
import Foundation

/// Judges whether the lens is at about hip height (spec §4.2: "lens at hip height").
///
/// A level camera sees everything at its own height on the horizontal line through the picture centre. So if the
/// runner's hips sit on that line the lens is at hip height; if they sit below it the lens is higher than the
/// hips. Dividing the offset by the runner's apparent height cancels the distance:
/// `(lens height − hip height) / body height = (hip row − horizon row) / body height in pixels`.
///
/// A tilted lens moves the horizon line by `focal length · tan(tilt)`. That is corrected when the field of view
/// is known; without it the estimate is only given when the phone is level to within a degree.
enum LensHeightEstimator {
    /// Lens height above the hips as a share of body height: positive = lens too HIGH, negative = too low.
    /// `nil` when it cannot be judged: nobody measurable in view, no motion reading, or a tilted phone with an
    /// unknown field of view.
    static func offsetShareOfBodyHeight(pose: PoseFrame, frameSize: PixelSize, motion: MotionSample?, fieldOfViewDegrees: Double?,
                                        minimumConfidence: Double, maxUncorrectedTiltDegrees: Double) -> Double? {
        guard let motion, let down = motion.gravityDown, down.length > 0 else { return nil }
        let framing = RunnerFraming.measure(pose: pose, frameSize: frameSize, gravityDown: down, minimumConfidence: minimumConfidence)
        guard let bodyHeight = framing.bodyHeightPixels, bodyHeight > 0, let hip = hipPoint(pose, minimumConfidence: minimumConfidence) else { return nil }

        var horizonShift = 0.0
        if let focal = focalLengthPixels(frameSize: frameSize, fieldOfViewDegrees: fieldOfViewDegrees) {
            // Looking up (positive tilt) pushes the horizon towards the bottom of the picture.
            horizonShift = focal * tan(Angles.radians(fromDegrees: motion.tiltDegrees))
        } else if abs(motion.tiltDegrees) > maxUncorrectedTiltDegrees {
            return nil
        }
        let centre = Vector2(x: frameSize.width / 2, y: frameSize.height / 2)
        let hipBelowHorizon = (hip - centre).dot(down.normalized) - horizonShift
        return hipBelowHorizon / bodyHeight
    }

    /// Focal length in pixels from the field of view across the long side of the picture.
    static func focalLengthPixels(frameSize: PixelSize, fieldOfViewDegrees: Double?) -> Double? {
        guard let fieldOfViewDegrees, fieldOfViewDegrees.isFinite, fieldOfViewDegrees > 1, fieldOfViewDegrees < 179 else { return nil }
        let longSide = max(frameSize.width, frameSize.height)
        guard longSide > 0 else { return nil }
        return longSide / 2 / tan(Angles.radians(fromDegrees: fieldOfViewDegrees / 2))
    }

    /// Camera-to-runner distance in metres: `focal length · height / body height in pixels`.
    static func distanceMeters(bodyHeightPixels: Double?, runnerHeightCm: Double?, frameSize: PixelSize, fieldOfViewDegrees: Double?) -> Double? {
        guard let bodyHeightPixels, bodyHeightPixels > 0, let runnerHeightCm, runnerHeightCm > 0,
              let focal = focalLengthPixels(frameSize: frameSize, fieldOfViewDegrees: fieldOfViewDegrees) else { return nil }
        return focal * (runnerHeightCm / 100) / bodyHeightPixels
    }

    /// hipMid when both hips are confident, else the root joint, else whichever hip is.
    static func hipPoint(_ pose: PoseFrame, minimumConfidence: Double) -> Vector2? {
        func confident(_ joint: JointName) -> Vector2? {
            guard let keypoint = pose.joints[joint], keypoint.confidence >= minimumConfidence else { return nil }
            return keypoint.position
        }
        if let left = confident(.leftHip), let right = confident(.rightHip) { return (left + right) / 2 }
        return confident(.root) ?? confident(.leftHip) ?? confident(.rightHip)
    }
}
