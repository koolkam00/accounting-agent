import Foundation

/// One thing to say out loud.
public struct GuidancePhrase: Sendable, Equatable, Hashable {
    public enum Kind: String, Sendable, CaseIterable, Hashable {
        /// The capture moved on: said at once, replacing whatever was being said.
        case stateChange
        /// What to fix about a failing check: rate-limited.
        case checkHint
        /// A countdown number.
        case countdown
    }

    public var text: String
    public var kind: Kind

    public init(text: String, kind: Kind) {
        self.text = text
        self.kind = kind
    }

    /// State changes cut in; hints and countdown numbers wait their turn.
    public var interruptsSpeech: Bool { kind == .stateChange }
}
