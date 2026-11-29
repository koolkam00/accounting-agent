import Foundation

/// How the phone is propped up while filming. It fixes which way "up" is in the recorded picture.
///
/// The landscape cases are named like the INTERFACE orientation (and `AVCaptureVideoOrientation`):
/// `landscapeRight` means the phone's bottom edge (charging port) is on your right as you look at the screen.
public enum CaptureOrientation: String, Codable, Sendable, CaseIterable, Hashable {
    /// Upright, bottom edge down.
    case portrait
    /// Upside down, bottom edge up.
    case portraitUpsideDown
    /// Bottom edge (charging port) on the right. The back camera's native sensor orientation.
    case landscapeRight
    /// Bottom edge (charging port) on the left.
    case landscapeLeft

    /// Rotation, in degrees, that turns the BACK camera's native sensor picture upright for this orientation
    /// (the value for `AVCaptureConnection.videoRotationAngle`): the sensor is mounted in `landscapeRight`,
    /// so that case needs no rotation and portrait needs a quarter turn.
    public var backCameraRotationAngle: Double {
        switch self {
        case .landscapeRight: 0
        case .portrait: 90
        case .landscapeLeft: 180
        case .portraitUpsideDown: 270
        }
    }

    /// True for the two landscape orientations (the upright picture is wider than tall).
    public var isLandscape: Bool { self == .landscapeLeft || self == .landscapeRight }
}
