import Foundation

/// Outcome of one live check.
public enum LiveCheckState: String, Codable, Sendable, CaseIterable, Hashable {
    /// Fine.
    case pass
    /// Usable, but the result will be less certain. Never stops the capture.
    case warn
    /// Not usable as it is.
    case fail
    /// Cannot be judged right now (no reading yet, or nobody in the picture).
    case unknown

    /// Text label shown with the status (status is never conveyed by colour alone).
    public var label: String {
        switch self {
        case .pass: "OK"
        case .warn: "Could be better"
        case .fail: "Needs fixing"
        case .unknown: "Waiting"
        }
    }

    /// SF Symbol shown with the status.
    public var symbolName: String {
        switch self {
        case .pass: "checkmark.circle.fill"
        case .warn: "exclamationmark.triangle.fill"
        case .fail: "xmark.octagon.fill"
        case .unknown: "questionmark.circle"
        }
    }
}

/// Whether a check can stop the capture.
public enum LiveCheckSeverity: String, Codable, Sendable, CaseIterable, Hashable {
    /// Recording cannot start until the check is `.pass` or `.warn`.
    case blocking
    /// Shown and spoken, never stops the capture.
    case advisory
}
