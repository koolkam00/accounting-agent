import Core
import Foundation

/// Every user-facing string CaptureKit can produce, for copy lints (`CopySafety`) here and repo-wide.
public enum CaptureCopy {
    /// Check titles, state labels, check messages and hints, failure messages and the spoken script.
    public static var allUserFacingStrings: [String] {
        var strings: [String] = []
        strings += LiveCheckID.allCases.map(\.title)
        strings += LiveCheckState.allCases.map(\.label)
        strings += LiveCheckWording.allCases.map(\.message)
        strings += LiveCheckWording.allCases.compactMap(\.hint)
        strings += CaptureFailureReason.allCases.map(\.message)
        strings += GuidanceCopy.all
        return strings
    }
}
