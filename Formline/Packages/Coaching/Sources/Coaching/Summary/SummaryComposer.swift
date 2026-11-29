import Core

/// Templated, deterministic summaries. No model, no randomness: the same input always gives the same words.
///
/// Rules: lead with the Focus; never more than a handful of numbers; say plainly why to read the numbers
/// with care; never a score.
public struct SummaryComposer: Sendable {
    /// A result summary never lists more than this many numbers (headline, paragraphs and caveats together).
    /// The templates are written to stay under it with any text provider that renders a value as one number.
    public static let maximumNumbers = 5
    /// At most this many caveats are shown; session warnings come first.
    public static let maximumCaveats = 4
    /// Values quoted when nothing stands out.
    static let maximumReferenceValues = 3

    /// Renders every number. Inject the presenter the results screen uses so the summary matches it exactly.
    public let text: any MetricTextProviding
    /// Metrics whose flag is off are never quoted.
    public let flags: FeatureFlags

    /// - Parameters:
    ///   - text: How values, changes and confidence tiers are worded. Defaults to metric units, flexion angles.
    ///   - flags: Metrics whose flag is off are never quoted, and a Focus on one is not explained.
    public init(text: any MetricTextProviding = StandardMetricText(), flags: FeatureFlags = .defaults) {
        self.text = text
        self.flags = flags
    }

    /// The summary shown with a result.
    public func resultSummary(for analysis: SessionAnalysis) -> ResultSummary {
        switch analysis.focus.state {
        case .priorities:
            let cueEngine = CueEngine(flags: flags)
            let focus = analysis.focus.items.prefix(FocusSelection.maximumItems).compactMap { item in
                cueEngine.cue(for: item, in: analysis).map { (item: item, cue: $0) }
            }
            // A Focus this build cannot speak to (flag off, or not a Focus-eligible metric) is not guessed at.
            guard let lead = focus.first else { return notEnoughSummary(for: analysis) }

            var paragraphs = [observation(for: lead.item, in: analysis), SummaryCopy.whatToTry + lead.cue.whatToTry]
            if focus.count > 1 {
                let second = focus[1]
                paragraphs.append(SummaryCopy.alsoWorthALook + observation(for: second.item, in: analysis)
                    + " " + SummaryCopy.theCue + second.cue.headline + ".")
            }
            paragraphs.append(SummaryCopy.refilmNudge)
            let reasons = focus.flatMap { analysis.value(for: $0.item.metric)?.confidence.reasons ?? [] }
            return ResultSummary(headline: SummaryCopy.focusPrefix + lead.cue.headline, paragraphs: paragraphs,
                                 caveats: caveats(for: analysis, reasons: reasons))

        case .nothingStandsOut:
            var paragraphs = [SummaryCopy.nothingStandsOutBody]
            let references = referenceValues(in: analysis)
            if !references.isEmpty {
                paragraphs.append(SummaryCopy.forReference + references.joined(separator: ", ") + ".")
            }
            paragraphs.append(SummaryCopy.nothingToChange)
            let reasons = analysis.metrics.filter(\.isReported).flatMap(\.confidence.reasons)
            return ResultSummary(headline: SummaryCopy.nothingStandsOutHeadline, paragraphs: paragraphs,
                                 caveats: caveats(for: analysis, reasons: reasons))

        case .notEnoughConfidence:
            return notEnoughSummary(for: analysis)
        }
    }

    // MARK: - Pieces

    private func notEnoughSummary(for analysis: SessionAnalysis) -> ResultSummary {
        let reasons = analysis.metrics.flatMap(\.confidence.reasons)
        let tips = FilmingGuidance.tips(for: reasons, limit: 2)
        return ResultSummary(
            headline: SummaryCopy.notEnoughHeadline,
            paragraphs: [SummaryCopy.notEnoughBody, SummaryCopy.forTheNextClip + tips.joined(separator: " ")],
            caveats: caveats(for: analysis, reasons: reasons))
    }

    /// "Cadence: 158 spm, below the range that is typical for runners at your pace. Medium confidence."
    /// The range is worded by `BandReference`, so an unknown speed or a personal band is never described as
    /// a comparison with runners at the same pace.
    func observation(for item: FocusItem, in analysis: SessionAnalysis) -> String {
        let value = analysis.value(for: item.metric)
        let name = text.name(for: item.metric)
        let direction = item.direction == .aboveBand ? "above" : "below"
        let reference = BandReference(value).rangePhrase
        var sentence: String
        if let number = value?.value {
            sentence = "\(name): \(text.valueText(number, for: item.metric)), \(direction) \(reference)."
        } else {
            sentence = "\(name) is \(direction) \(reference)."
        }
        if let tier = value?.confidence.tier { sentence += " " + text.confidenceLabel(for: tier) + "." }
        return sentence
    }

    /// Up to three confident headline values, e.g. "Cadence 172 spm".
    private func referenceValues(in analysis: SessionAnalysis) -> [String] {
        confidentValues(in: analysis, order: Self.displayOrder(for: analysis.capture.view))
            .prefix(Self.maximumReferenceValues)
            .compactMap { value in value.value.map { "\(text.name(for: value.metric)) \(text.valueText($0, for: value.metric))" } }
    }

    /// Reported values at medium confidence or better, in the given order, for metrics this build may show.
    func confidentValues(in analysis: SessionAnalysis, order: [MetricID]) -> [MetricValue] {
        order.compactMap { metric in
            guard flags.allows(metric), let value = analysis.value(for: metric),
                  value.isReported, value.confidence.tier >= .medium else { return nil }
            return value
        }
    }

    private func caveats(for analysis: SessionAnalysis, reasons: [ConfidenceReason]) -> [String] {
        CaveatCopy.caveats(warnings: analysis.warnings, reasons: reasons, limit: Self.maximumCaveats)
    }

    /// Which values to quote first when there is room for only a few.
    static func displayOrder(for view: CameraView) -> [MetricID] {
        switch view {
        case .side:
            [.cadence, .groundContactTime, .verticalOscillation, .trunkLean, .footLandingDistance,
             .kneeFlexionAtIC, .peakStanceKneeFlexion, .shankAngleAtIC, .verticalRatio, .dutyFactor, .speed]
        case .rear:
            [.pelvicDropLeft, .pelvicDropRight, .stepWidth, .kneeFrontalAngleLeft, .kneeFrontalAngleRight]
        }
    }
}

/// Fixed strings of result summaries and share cards.
enum SummaryCopy {
    static let focusPrefix = "Focus: "
    static let whatToTry = "What to try: "
    static let alsoWorthALook = "Also worth a look: "
    static let theCue = "The cue: "
    static let refilmNudge = "Give it three weeks, then film again the same way to see whether the change is real."

    static let nothingStandsOutHeadline = "Nothing stands out"
    static let nothingStandsOutBody = "Everything Formline could measure with confidence sits inside its typical range."
    static let forReference = "For reference: "
    static let nothingToChange = "There is nothing to change. Film again in a few weeks to build your personal baseline."

    static let notEnoughHeadline = "Not enough to go on"
    static let notEnoughBody = "This clip did not give enough confident measurements to pick a focus, and Formline would rather show nothing than guess."
    static let forTheNextClip = "For the next clip: "

    static let shareFocusNothing = "Focus: nothing stands out"
    static let shareFocusNotEnough = "Focus: not enough to go on from this clip"
    static let shareAlso = " · Also: "
}
