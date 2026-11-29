import Core
import Foundation

/// Chooses the camera format: "highest frame rate first — 240, then 120, then 60 — at ≥ 1080p when possible,
/// never one that needs audio".
///
/// The rule, in order:
/// 1. Formats that need sound capture, or whose short side is under `minimumShortSide`, are never candidates.
/// 2. Walk the frame-rate tiers 240 → 120 → 60. At the first tier any candidate supports, pick from that tier:
///    a 1080p-or-better format if there is one, otherwise the best smaller one. Frame rate outranks
///    resolution because step timing is what a higher frame rate buys (S8 is `high` only at 240 fps).
/// 3. Within a tier and resolution class: the SMALLEST picture that is still ≥ 1080p (4K quadruples the work
///    and the file for no gain in keypoints), then not binned, then standard dynamic range, then the widest
///    field of view, then the camera's own order.
/// 4. If no candidate reaches 60 fps, take the fastest one at its own top rate; the frame-rate live check then fails.
public struct FormatSelector: Sendable, Equatable {
    /// Frame-rate tiers, best first.
    public static let preferredFrameRates: [Double] = [240, 120, 60]
    /// Short side that counts as "1080p".
    public static let fullResolutionShortSide = 1080
    /// Nothing smaller than 720p is ever chosen: keypoints get too coarse.
    public static let minimumShortSide = 720
    /// Slack when comparing frame rates, fps.
    public static let frameRateTolerance = 0.5

    public init() {}

    /// The format and frame rate to use, or `nil` when no format is usable at all.
    public func select(from formats: [CaptureFormatDescriptor]) -> FormatSelection? {
        let candidates = formats.filter { !$0.requiresAudio && $0.shortSide >= Self.minimumShortSide && $0.maxFrameRate > 0 }
        for frameRate in Self.preferredFrameRates {
            let atTier = candidates.filter { $0.supports(frameRate: frameRate) }
            if let best = best(of: atTier) {
                return FormatSelection(format: best, frameRate: frameRate)
            }
        }
        // Below 60 fps everywhere: the fastest there is, then the same preferences.
        guard let fastest = candidates.map(\.maxFrameRate).max() else { return nil }
        let atFastest = candidates.filter { $0.maxFrameRate >= fastest - Self.frameRateTolerance }
        return best(of: atFastest).map { FormatSelection(format: $0, frameRate: $0.maxFrameRate) }
    }

    private func best(of formats: [CaptureFormatDescriptor]) -> CaptureFormatDescriptor? {
        formats.min { isPreferred($0, over: $1) }
    }

    /// Strict ordering: true when `a` should be chosen over `b`.
    private func isPreferred(_ a: CaptureFormatDescriptor, over b: CaptureFormatDescriptor) -> Bool {
        let aFull = a.shortSide >= Self.fullResolutionShortSide
        let bFull = b.shortSide >= Self.fullResolutionShortSide
        if aFull != bFull { return aFull }
        if a.pixelCount != b.pixelCount {
            // At or above 1080p smaller is better; below it bigger is better.
            return aFull ? a.pixelCount < b.pixelCount : a.pixelCount > b.pixelCount
        }
        if a.isBinned != b.isBinned { return !a.isBinned }
        if a.isHighDynamicRange != b.isHighDynamicRange { return !a.isHighDynamicRange }
        let aView = a.fieldOfViewDegrees ?? 0
        let bView = b.fieldOfViewDegrees ?? 0
        if aView != bView { return aView > bView }
        return a.id < b.id
    }
}
