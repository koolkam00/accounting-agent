import Core

/// Plain-language summary of two sessions compared.
public struct ComparisonSummary: Codable, Sendable, Equatable {
    /// `realChange` when at least one measurement moved by more than its smallest real change,
    /// `withinNoise` when the sessions are comparable and none did, `notComparable` when they were filmed
    /// too differently. `nil` when the sessions are comparable but no measurement could be given a verdict.
    public var overall: ComparisonVerdict?
    public var headline: String
    public var paragraphs: [String]
    public var caveats: [String]

    public init(overall: ComparisonVerdict?, headline: String, paragraphs: [String], caveats: [String] = []) {
        self.overall = overall
        self.headline = headline
        self.paragraphs = paragraphs
        self.caveats = caveats
    }

    public var allStrings: [String] { [headline] + paragraphs + caveats }
}
