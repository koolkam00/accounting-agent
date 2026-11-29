import Core

/// What a value was judged against. It decides how copy words the comparison, so the text never claims a
/// comparison the analysis did not make.
enum BandReference: Sendable, Equatable, CaseIterable {
    /// The population band for the runner's own speed.
    case population
    /// The population band, but the runner's speed was unknown, so the default (3.3 m/s) row was used
    /// (spec §4: "If speed is unknown, use the 3.3 m/s row and add the `speedUnknown` reason").
    /// Saying "at your pace" here would be untrue.
    case populationAtDefaultSpeed
    /// The runner's own rolling band (spec §4.1 personal baseline).
    case personal

    /// The reference for a metric value; `.population` when the value is not available.
    init(_ value: MetricValue?) {
        guard let value else {
            self = .population
            return
        }
        if value.band?.source == .personal {
            self = .personal
        } else if value.annotations.contains(.defaultSpeedBand) || value.confidence.reasons.contains(.speedUnknown) {
            self = .populationAtDefaultSpeed
        } else {
            self = .population
        }
    }

    /// Completes "… than {typical}." in a cue, e.g. "Your cadence is lower than is typical for runners at your pace."
    var comparisonPhrase: String {
        switch self {
        case .population: "is typical for runners at your pace"
        case .populationAtDefaultSpeed: "is typical for runners at a moderate pace"
        case .personal: "is usual for you in your recent sessions"
        }
    }

    /// Completes "above …" / "below …" in a summary, e.g. "below the range that is typical for runners at your pace".
    var rangePhrase: String {
        switch self {
        case .population: "the range that is typical for runners at your pace"
        case .populationAtDefaultSpeed: "the range that is typical for runners at a moderate pace"
        case .personal: "your own recent range"
        }
    }
}
