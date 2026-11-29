import AVFoundation
import Foundation

extension RuntimeMode {
    /// The mode for this launch. Read once by the composition root and passed down; nothing else calls it.
    static func current(processInfo: ProcessInfo = .processInfo) -> RuntimeMode {
        detect(
            arguments: processInfo.arguments,
            environment: processInfo.environment,
            hasCamera: deviceHasCamera()
        )
    }

    /// Whether any video capture device exists. Looking a device up does not ask for camera permission
    /// and does not start a capture session.
    private static func deviceHasCamera() -> Bool {
        AVCaptureDevice.default(for: .video) != nil
    }
}
