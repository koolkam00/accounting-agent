import Core
import Foundation

/// One camera format, described with plain values so the choice between formats is pure logic.
/// On a device each descriptor mirrors one `AVCaptureDevice.Format`.
public struct CaptureFormatDescriptor: Sendable, Equatable, Hashable, Identifiable {
    /// Position of the format in the camera's own list; the adapter uses it to find the format again.
    public var id: Int
    /// Sensor-native pixel size (landscape: `width ≥ height`).
    public var width: Int
    public var height: Int
    /// Slowest and fastest frame rate the format supports.
    public var minFrameRate: Double
    public var maxFrameRate: Double
    /// True for a format that can only be used together with sound capture. Formline never films with sound,
    /// so such a format is never chosen.
    public var requiresAudio: Bool
    /// True when the sensor bins pixels for this format (less detail at the same size).
    public var isBinned: Bool
    /// True for 10-bit high-dynamic-range formats (heavier to process, no benefit for keypoints).
    public var isHighDynamicRange: Bool
    /// Horizontal field of view, degrees.
    public var fieldOfViewDegrees: Double?

    public init(id: Int, width: Int, height: Int, minFrameRate: Double = 1, maxFrameRate: Double, requiresAudio: Bool = false,
                isBinned: Bool = false, isHighDynamicRange: Bool = false, fieldOfViewDegrees: Double? = nil) {
        self.id = id
        self.width = width
        self.height = height
        self.minFrameRate = minFrameRate
        self.maxFrameRate = maxFrameRate
        self.requiresAudio = requiresAudio
        self.isBinned = isBinned
        self.isHighDynamicRange = isHighDynamicRange
        self.fieldOfViewDegrees = fieldOfViewDegrees
    }

    /// The shorter side: 1080 for "1080p", 720 for "720p", whatever the aspect ratio.
    public var shortSide: Int { min(width, height) }
    public var pixelCount: Int { width * height }

    /// True when the format can run at `frameRate` (with the tolerance of nominal rates such as 239.76).
    public func supports(frameRate: Double) -> Bool {
        maxFrameRate >= frameRate - FormatSelector.frameRateTolerance && minFrameRate <= frameRate + FormatSelector.frameRateTolerance
    }
}

/// The outcome of `FormatSelector`.
public struct FormatSelection: Sendable, Equatable {
    public var format: CaptureFormatDescriptor
    /// The frame rate to run the format at.
    public var frameRate: Double
    public var tier: FPSTier

    public init(format: CaptureFormatDescriptor, frameRate: Double) {
        self.format = format
        self.frameRate = frameRate
        tier = FPSTier(fps: frameRate)
    }
}
