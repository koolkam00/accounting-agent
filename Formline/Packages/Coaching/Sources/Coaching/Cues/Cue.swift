/// One thing to think about while running, for one Focus item.
public struct Cue: Codable, Sendable, Equatable {
    /// Short imperative, e.g. "Land closer to under your hips".
    public var headline: String
    /// One or two sentences: how to practise the cue.
    public var whatToTry: String
    /// The feedback a runner can sense when the cue is working.
    public var whatToNotice: String
    /// What was observed and what it is associated with. Never a claim about what leads to what.
    public var why: String

    /// Creates a cue from its four parts.
    public init(headline: String, whatToTry: String, whatToNotice: String, why: String) {
        self.headline = headline
        self.whatToTry = whatToTry
        self.whatToNotice = whatToNotice
        self.why = why
    }

    /// Every string of the cue, for the copy lint.
    public var allStrings: [String] { [headline, whatToTry, whatToNotice, why] }
}
