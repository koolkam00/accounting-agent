import Core

/// Coordinate conversions between Vision's conventions and Core's, kept free of the Vision framework so they are
/// unit-tested on every platform.
///
/// Vision reports points NORMALISED to 0…1 with the origin at the BOTTOM-left of the upright picture (it is told
/// the buffer's orientation, so its answers are already relative to the upright image). Core wants upright
/// PIXELS with the origin at the TOP-left and +y pointing down.
public enum VisionGeometry {
    /// Vision's documentation: "Ignore any recognized points with a confidence value of 0, because they're
    /// invalid." Barely-above-zero points are no better, so joints under this confidence are left out as well.
    public static let defaultMinimumJointConfidence = 0.1

    /// A Vision point as an upright-pixel position: `x·width`, `(1 − y)·height`.
    public static func pixel(normalizedX: Double, normalizedY: Double, uprightSize: PixelSize) -> Vector2 {
        Vector2(x: normalizedX * uprightSize.width, y: (1 - normalizedY) * uprightSize.height)
    }

    /// The keypoint for one recognised joint, or `nil` when the joint should be treated as not found: confidence
    /// 0 or below `minimumConfidence`, or any non-finite number. Confidence is clamped to 0…1.
    public static func keypoint(normalizedX: Double, normalizedY: Double, confidence: Double, uprightSize: PixelSize,
                                minimumConfidence: Double = defaultMinimumJointConfidence) -> Keypoint? {
        guard normalizedX.isFinite, normalizedY.isFinite, confidence.isFinite,
              confidence > 0, confidence >= minimumConfidence else { return nil }
        let position = pixel(normalizedX: normalizedX, normalizedY: normalizedY, uprightSize: uprightSize)
        guard position.x.isFinite, position.y.isFinite else { return nil }
        return Keypoint(x: position.x, y: position.y, confidence: min(1, confidence))
    }
}
