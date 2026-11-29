import Foundation

/// One live check's verdict, with the words to show and say.
public struct LiveCheckResult: Codable, Sendable, Equatable, Hashable, Identifiable {
    public var id: LiveCheckID
    public var state: LiveCheckState
    public var severity: LiveCheckSeverity
    /// What the app sees, e.g. "The phone is leaning to one side."
    public var message: String
    /// What to do about it, short enough to be spoken. `nil` when there is nothing to do.
    public var hint: String?

    public init(id: LiveCheckID, state: LiveCheckState, severity: LiveCheckSeverity, message: String, hint: String? = nil) {
        self.id = id
        self.state = state
        self.severity = severity
        self.message = message
        self.hint = hint
    }

    /// True when this check stops the capture: a blocking check that is failing or cannot be judged.
    /// A warning never blocks (60 fps is a warning, and the spec analyses 60 fps clips).
    public var blocksCapture: Bool {
        severity == .blocking && (state == .fail || state == .unknown)
    }
}
