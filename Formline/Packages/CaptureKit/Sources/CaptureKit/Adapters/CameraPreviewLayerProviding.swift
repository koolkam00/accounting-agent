#if os(iOS)
import AVFoundation
import Foundation

/// Hands the app the live preview layer for its `UIViewRepresentable` (the one place UIKit is used, spec §1).
public protocol CameraPreviewLayerProviding: AnyObject, Sendable {
    /// A new preview layer attached to the capture session. Create it and use it on the main actor.
    @MainActor func makePreviewLayer() -> AVCaptureVideoPreviewLayer
}
#endif
