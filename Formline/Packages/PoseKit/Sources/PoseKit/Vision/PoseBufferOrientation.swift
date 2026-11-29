import Core

/// How a frame's pixel buffer has to be turned to be upright — the unmirrored EXIF orientations, with the same
/// meaning as the `CGImagePropertyOrientation` cases of the same name.
///
/// Core's `VideoFrame.size` is the UPRIGHT size, but a pixel buffer carries no orientation of its own: a camera or
/// a movie decoder may hand over frames in the sensor's landscape layout even though the clip is shown in portrait.
/// The detectors must be told, because they look for upright people and report positions in the upright picture.
public enum PoseBufferOrientation: String, Sendable, Equatable, CaseIterable, Codable {
    /// The buffer is already upright.
    case up
    /// The buffer's content is turned 90° counter-clockwise; show it turned 90° clockwise.
    /// This is what the iPhone's back camera delivers while the phone is held in portrait.
    case right
    /// The buffer is upside down.
    case down
    /// The buffer's content is turned 90° clockwise; show it turned 90° counter-clockwise.
    case left

    /// `true` when upright width and height are the buffer's height and width.
    public var swapsDimensions: Bool { self == .left || self == .right }

    /// Upright size of a buffer stored with this orientation.
    public func uprightSize(ofBuffer size: PixelSize) -> PixelSize {
        swapsDimensions ? PixelSize(width: size.height, height: size.width) : size
    }

    /// The orientation to assume for a buffer of `bufferSize` belonging to a frame whose upright size is
    /// `uprightSize`, when the source does not say:
    /// - same shape (both landscape, both portrait, or square) → `.up`: the buffer is taken to be upright already;
    /// - shapes swapped (a landscape buffer for a portrait frame, or the reverse) → `whenRotated`, `.right` by
    ///   default (see the case's note). A source that delivers the other quarter turn must say so.
    ///
    /// Only the shapes are compared, so a scaled-down buffer resolves the same way as a full-size one.
    public static func resolve(bufferSize: PixelSize, uprightSize: PixelSize, whenRotated: PoseBufferOrientation = .right) -> PoseBufferOrientation {
        let bufferIsWide = bufferSize.width > bufferSize.height
        let bufferIsTall = bufferSize.width < bufferSize.height
        let frameIsWide = uprightSize.width > uprightSize.height
        let frameIsTall = uprightSize.width < uprightSize.height
        let isSwapped = (bufferIsWide && frameIsTall) || (bufferIsTall && frameIsWide)
        guard isSwapped else { return .up }
        return whenRotated.swapsDimensions ? whenRotated : .right
    }
}
