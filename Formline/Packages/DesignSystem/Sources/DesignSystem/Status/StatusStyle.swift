import Foundation

/// How one status is shown: a text label, an SF Symbol and a colour. The label and the symbol carry the
/// meaning on their own, so the colour is always redundant (spec §1: status is never conveyed by colour alone).
public struct StatusStyle: Sendable, Equatable, Hashable {
    /// The product phrase shown next to the symbol, e.g. "Worth watching".
    public let label: String
    /// A shorter form for tight layouts, e.g. "Watch". Still a word, never just a colour.
    public let shortLabel: String
    /// SF Symbol name (see `IconName`).
    public let symbol: String
    /// Colour of the label, symbol and outline.
    public let foreground: ColorToken
    /// Tinted container colour behind them.
    public let background: ColorToken
    /// What VoiceOver reads. Self-contained: makes sense without the surrounding row.
    public let accessibilityLabel: String

    /// - Parameter accessibilityLabel: Defaults to `label`.
    public init(label: String, shortLabel: String, symbol: String, foreground: ColorToken, background: ColorToken,
                accessibilityLabel: String? = nil) {
        self.label = label
        self.shortLabel = shortLabel
        self.symbol = symbol
        self.foreground = foreground
        self.background = background
        self.accessibilityLabel = accessibilityLabel ?? label
    }
}
