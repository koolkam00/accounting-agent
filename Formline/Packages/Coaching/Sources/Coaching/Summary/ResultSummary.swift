/// Plain-language summary of one analysed clip. It leads with the Focus and never contains a score.
public struct ResultSummary: Codable, Sendable, Equatable {
    public var headline: String
    public var paragraphs: [String]
    /// Why to read the numbers with care, from the session's warnings and confidence reasons.
    public var caveats: [String]

    public init(headline: String, paragraphs: [String], caveats: [String] = []) {
        self.headline = headline
        self.paragraphs = paragraphs
        self.caveats = caveats
    }

    public var allStrings: [String] { [headline] + paragraphs + caveats }
}
