import Core

/// Static text for one Focus pair. Tokens: `{typical}` (which band the value was judged against) and
/// `{side}` ("left" / "right" for per-side rear-view metrics).
struct CueTemplate: Sendable, Equatable {
    var headline: String
    var whatToTry: String
    var whatToNotice: String
    /// What was seen, ending in "than {typical}." so it reads correctly for a population or a personal band.
    var observation: String
    /// What that is associated with, and how strong the evidence is.
    var association: String

    static let typicalToken = "{typical}"
    static let sideToken = "{side}"
    /// Standard phrase for a population band (contract C2).
    static let populationPhrase = "is typical for runners at your pace"
    /// Used instead when the value was judged against the runner's own rolling band.
    static let personalPhrase = "is usual for you in your recent sessions"

    func cue(bandSource: BandSource, side: BodySide?, observationOverride: String? = nil) -> Cue {
        func fill(_ text: String) -> String {
            text.replacing(Self.typicalToken, with: bandSource == .personal ? Self.personalPhrase : Self.populationPhrase)
                .replacing(Self.sideToken, with: side?.rawValue ?? "standing")
        }
        return Cue(headline: fill(headline), whatToTry: fill(whatToTry), whatToNotice: fill(whatToNotice),
                   why: fill(observationOverride ?? observation) + " " + fill(association))
    }
}
