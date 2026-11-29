/// Plain-language summary of one analysed clip. It leads with the Focus and never contains a score.
public struct ResultSummary: Codable, Sendable, Equatable {
    /// The Focus cue, or "Nothing stands out" / "Not enough to go on".
    public var headline: String
    /// What was seen, what to try, and when to film again. At most a handful of numbers.
    public var paragraphs: [String]
    /// Why to read the numbers with care, from the session's warnings and confidence reasons.
    public var caveats: [String]

    /// Creates a summary from its parts.
    public init(headline: String, paragraphs: [String], caveats: [String] = []) {
        self.headline = headline
        self.paragraphs = paragraphs
        self.caveats = caveats
    }

    /// Every string of the summary, for the copy lint.
    public var allStrings: [String] { [headline] + paragraphs + caveats }
}
