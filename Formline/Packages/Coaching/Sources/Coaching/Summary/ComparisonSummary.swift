import Core

/// Plain-language summary of two sessions compared.
public struct ComparisonSummary: Codable, Sendable, Equatable {
    /// `realChange` when at least one measurement moved by more than its smallest real change,
    /// `withinNoise` when the sessions are comparable and none did, `notComparable` when they were filmed
    /// too differently. `nil` when the sessions are comparable but no measurement could be given a verdict.
    public var overall: ComparisonVerdict?
    /// The verdict in a few words, e.g. "Within noise".
    public var headline: String
    /// What changed, quoting each change next to its smallest real change.
    public var paragraphs: [String]
    /// Differences in how the two sessions were filmed, and measurements without a verdict.
    public var caveats: [String]

    /// Creates a summary from its parts.
    public init(overall: ComparisonVerdict?, headline: String, paragraphs: [String], caveats: [String] = []) {
        self.overall = overall
        self.headline = headline
        self.paragraphs = paragraphs
        self.caveats = caveats
    }

    /// Every string of the summary, for the copy lint.
    public var allStrings: [String] { [headline] + paragraphs + caveats }
}
