import Core

/// The part of the upright frame handed to the FootPose model for one foot (see `FootPoseModelInterface`),
/// in upright pixels with the origin at the top-left.
public struct FootPoseCrop: Sendable, Equatable {
    /// Side of the square crop, in shank lengths (knee→ankle). The foot reaches about 0.5 shank lengths in front
    /// of the ankle, so one shank length to each side always holds it with room to spare.
    public static let sideInShankLengths = 2.0

    public var minX: Double
    public var minY: Double
    public var width: Double
    public var height: Double

    public init(minX: Double, minY: Double, width: Double, height: Double) {
        self.minX = minX
        self.minY = minY
        self.width = width
        self.height = height
    }

    /// The crop for one foot of `body`: a square centred on the ankle, `sideInShankLengths` shanks on a side,
    /// shifted back inside the picture where it would stick out (and cut down only if it is larger than the
    /// picture). `nil` when that side's knee or ankle is not confident enough to place it, or the image has no size.
    public static func region(for body: PoseFrame, side: BodySide, imageSize: PixelSize,
                              minimumConfidence: Double = PoseQuality.defaultMinimumConfidence) -> FootPoseCrop? {
        let leg = PoseQuality.confidentPositions(in: body, joints: [.knee(side), .ankle(side)], minimumConfidence: minimumConfidence)
        guard leg.count == 2, imageSize.width.isFinite, imageSize.height.isFinite, imageSize.width > 0, imageSize.height > 0 else { return nil }
        let ankle = leg[1]
        let squareSide = sideInShankLengths * leg[0].distance(to: ankle)
        guard squareSide > 0 else { return nil }
        let horizontal = fit(center: ankle.x, length: squareSide, limit: imageSize.width)
        let vertical = fit(center: ankle.y, length: squareSide, limit: imageSize.height)
        return FootPoseCrop(minX: horizontal.start, minY: vertical.start, width: horizontal.length, height: vertical.length)
    }

    /// Places an interval of `length` centred on `center` inside `0…limit`.
    private static func fit(center: Double, length: Double, limit: Double) -> (start: Double, length: Double) {
        guard length < limit else { return (0, limit) }
        let start = min(max(0, center - length / 2), limit - length)
        return (start, length)
    }

    /// A point the model reported (normalised to the crop, origin top-left) as an upright-pixel position.
    public func pixel(normalizedX: Double, normalizedY: Double) -> Vector2 {
        Vector2(x: minX + normalizedX * width, y: minY + normalizedY * height)
    }

    /// The crop as a Vision region of interest: normalised to the upright image, origin at the BOTTOM-left.
    /// Always inside the unit square (Vision refuses a region that is not).
    public func visionRegionOfInterest(in imageSize: PixelSize) -> (x: Double, y: Double, width: Double, height: Double) {
        guard imageSize.width > 0, imageSize.height > 0 else { return (0, 0, 1, 1) }
        let x = min(1, max(0, minX / imageSize.width))
        let top = min(1, max(0, minY / imageSize.height))
        let regionWidth = min(1 - x, max(0, width / imageSize.width))
        // Rounding must not push the flipped origin a hair below 0 or the far edge a hair above 1.
        let y = min(1, max(0, 1 - top - max(0, height / imageSize.height)))
        let regionHeight = min(1 - y, max(0, 1 - top - y))
        return (x, y, regionWidth, regionHeight)
    }
}
