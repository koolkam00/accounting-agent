import Core

/// Turns a Focus item into one cue. Pure and deterministic.
public struct CueEngine: Sendable {
    /// Decides which v1.1 metrics may be coached.
    public let flags: FeatureFlags

    /// - Parameter flags: A v1.1 metric gets a cue only when its flag is on.
    public init(flags: FeatureFlags = .defaults) {
        self.flags = flags
    }

    /// The cue for a Focus item, or `nil` when the pair can never be a Focus, its metric's flag is off, or
    /// `metrics` holds the item's value and that value is not reported at medium confidence or better.
    ///
    /// `metrics` are the session's values. They supply the runner's own cadence for the personal cadence
    /// range, what the value was judged against (runners at the same pace, runners at a moderate pace when the
    /// speed is unknown, or the runner's own recent sessions), and any annotations.
    public func cue(for item: FocusItem, metrics: [MetricValue] = []) -> Cue? {
        let target = FocusTarget(item)
        guard flags.allows(item.metric), let template = CueCatalog.template(for: target) else { return nil }
        let value = metrics.first { $0.metric == item.metric }
        // Spec §4.1: "Low-confidence values never get a status chip and are never used for the Focus."
        // The ranker enforces this; a Focus item that contradicts its own value is not coached here either.
        if let value, !(value.isReported && value.confidence.tier >= .medium) { return nil }
        var cue = template.cue(
            reference: BandReference(value),
            side: CueCatalog.side(for: item.metric),
            observationOverride: CueCatalog.observationOverride(for: target, annotations: value?.annotations ?? [])
        )
        if target == FocusTarget(metric: .cadence, direction: .belowBand),
           let cadence = value?.value, let range = CadenceRange(currentCadence: cadence) {
            cue.whatToTry = Self.cadenceAdvice(range)
        }
        return cue
    }

    /// The cue for a Focus item of a finished analysis.
    public func cue(for item: FocusItem, in analysis: SessionAnalysis) -> Cue? {
        cue(for: item, metrics: analysis.metrics)
    }

    /// Cues for the session's Focus, in Focus order. At most `FocusSelection.maximumItems`.
    public func cues(for analysis: SessionAnalysis) -> [Cue] {
        guard analysis.focus.state == .priorities else { return [] }
        return analysis.focus.items.prefix(FocusSelection.maximumItems).compactMap { cue(for: $0, in: analysis) }
    }

    /// Low cadence: a range worked out from this runner's cadence (+5 % to +10 %), never a fixed number.
    static func cadenceAdvice(_ range: CadenceRange) -> String {
        "On easy runs, aim for about \(range.text) steps per minute at your usual speed, a little quicker than in this clip. "
            + "Start at the low end for a minute at a time, and let your steps get shorter instead of pushing harder."
    }
}
