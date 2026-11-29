import Core

/// Static text for one Focus pair. Tokens: `{typical}` (what the value was judged against, see `BandReference`)
/// and `{side}` ("left" / "right" for per-side rear-view metrics).
struct CueTemplate: Sendable, Equatable {
    var headline: String
    var whatToTry: String
    var whatToNotice: String
    /// What was seen, ending in "than {typical}." so it reads correctly for every `BandReference`.
    var observation: String
    /// What that is associated with, and how strong the evidence is.
    var association: String

    static let typicalToken = "{typical}"
    static let sideToken = "{side}"

    /// Fills the tokens. `reference` words the comparison honestly: against runners at the runner's pace,
    /// against the default-pace band when the speed is unknown, or against the runner's own recent sessions.
    func cue(reference: BandReference, side: BodySide?, observationOverride: String? = nil) -> Cue {
        func fill(_ text: String) -> String {
            text.replacing(Self.typicalToken, with: reference.comparisonPhrase)
                .replacing(Self.sideToken, with: side?.rawValue ?? "standing")
        }
        return Cue(headline: fill(headline), whatToTry: fill(whatToTry), whatToNotice: fill(whatToNotice),
                   why: fill(observationOverride ?? observation) + " " + fill(association))
    }
}
