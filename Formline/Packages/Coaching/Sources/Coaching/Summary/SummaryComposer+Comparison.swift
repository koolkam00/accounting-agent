import Core

extension SummaryComposer {
    /// At most this many measurements are quoted in a comparison.
    static let maximumQuotedChanges = 3

    /// The summary shown when two sessions are compared.
    ///
    /// - Parameter focusMetrics: The Focus of the earlier session, so the summary leads with whether the thing
    ///   the runner worked on moved.
    public func comparisonSummary(for comparison: SessionComparison, focusMetrics: [MetricID] = []) -> ComparisonSummary {
        guard comparison.comparability.isComparable else {
            let differences = comparison.comparability.blockers.map(CaveatCopy.text(for:))
            return ComparisonSummary(
                overall: .notComparable, headline: ComparisonCopy.notComparableHeadline,
                paragraphs: [ComparisonCopy.notComparableBody,
                             ComparisonCopy.whatDiffers + CaveatCopy.list(differences) + ".",
                             ComparisonCopy.filmTheSameWay])
        }

        let usable = comparison.metrics.filter { flags.allows($0.metric) && $0.delta != nil && $0.minimumDetectableChange != nil }
        let real = ranked(usable.filter { $0.verdict == .realChange }, focusMetrics: focusMetrics)
        let noise = ranked(usable.filter { $0.verdict == .withinNoise }, focusMetrics: focusMetrics)
        var caveats = comparison.comparability.cautions.isEmpty ? []
            : [ComparisonCopy.worthKnowing + CaveatCopy.list(comparison.comparability.cautions.map(CaveatCopy.text(for:))) + "."]
        if comparison.metrics.contains(where: { $0.verdict == nil }) { caveats.append(ComparisonCopy.someWithoutVerdict) }

        if !real.isEmpty {
            let names = real.prefix(2).map { text.name(for: $0.metric) }
            var paragraphs = real.prefix(Self.maximumQuotedChanges).map {
                quote($0) + (roundsToTheSmallestRealChange($0) ? ComparisonCopy.isJustARealChange : ComparisonCopy.isRealChange)
            }
            if real.count > Self.maximumQuotedChanges { paragraphs.append(ComparisonCopy.moreRealChanges) }
            if !noise.isEmpty { paragraphs.append(ComparisonCopy.restWithinNoise) }
            return ComparisonSummary(
                overall: .realChange,
                headline: ComparisonCopy.realChangeHeadline + CaveatCopy.list(names) + (real.count > 2 ? ComparisonCopy.andMore : ""),
                paragraphs: paragraphs, caveats: caveats)
        }
        if let example = noise.first {
            return ComparisonSummary(
                overall: .withinNoise, headline: ComparisonCopy.withinNoiseHeadline,
                paragraphs: [ComparisonCopy.withinNoiseBody, ComparisonCopy.forExample + quote(example) + ".", ComparisonCopy.keepGoing],
                caveats: caveats)
        }
        return ComparisonSummary(overall: nil, headline: ComparisonCopy.noVerdictHeadline,
                                 paragraphs: [ComparisonCopy.noVerdictBody], caveats: caveats)
    }

    /// "Cadence +6 spm (smallest real change: 3 spm)"
    private func quote(_ metric: MetricComparison) -> String {
        let delta = metric.delta.map { text.deltaText($0, for: metric.metric) } ?? ""
        let smallest = metric.minimumDetectableChange.map { text.magnitudeText($0, for: metric.metric) } ?? ""
        return "\(text.name(for: metric.metric)) \(delta) (\(ComparisonCopy.smallestRealChange): \(smallest))"
    }

    /// True when the change and its smallest real change read the same once rounded for display
    /// ("+3 spm" against "3 spm" for a change of 3.4). Saying "more than" next to two equal numbers would look
    /// like a mistake, so the copy says "just over" instead.
    private func roundsToTheSmallestRealChange(_ metric: MetricComparison) -> Bool {
        guard let delta = metric.delta, let smallest = metric.minimumDetectableChange else { return false }
        return text.magnitudeText(delta, for: metric.metric) == text.magnitudeText(smallest, for: metric.metric)
    }

    /// Focus metrics first, then the largest change relative to its smallest real change, then catalog key.
    private func ranked(_ metrics: [MetricComparison], focusMetrics: [MetricID]) -> [MetricComparison] {
        func ratio(_ metric: MetricComparison) -> Double {
            guard let delta = metric.delta, let smallest = metric.minimumDetectableChange, smallest > 0 else { return 0 }
            return abs(delta) / smallest
        }
        func focusRank(_ metric: MetricComparison) -> Int { focusMetrics.firstIndex(of: metric.metric) ?? Int.max }
        return metrics.sorted { lhs, rhs in
            if focusRank(lhs) != focusRank(rhs) { return focusRank(lhs) < focusRank(rhs) }
            if ratio(lhs) != ratio(rhs) { return ratio(lhs) > ratio(rhs) }
            return lhs.metric.rawValue < rhs.metric.rawValue
        }
    }
}

/// Fixed strings of comparison summaries. Standard phrases: "real change", "within noise", "not comparable",
/// "smallest real change", "not enough to go on".
enum ComparisonCopy {
    static let smallestRealChange = "smallest real change"

    static let notComparableHeadline = "Not comparable"
    static let notComparableBody = "These two sessions were filmed too differently to compare fairly, so no changes are reported."
    static let whatDiffers = "What differs: "
    static let filmTheSameWay = "To compare, film the same way each time: same side, same surface, same speed."

    static let realChangeHeadline = "Real change: "
    static let andMore = " and more"
    static let isRealChange = ". That is more than the smallest real change, so it is a real change."
    static let isJustARealChange = ". That is just over the smallest real change, so it is a real change."
    static let moreRealChanges = "Other measurements also show a real change; open them for the detail."
    static let restWithinNoise = "Everything else that could be compared is within noise."

    static let withinNoiseHeadline = "Within noise"
    /// §4.7: within noise means |Δ| ≤ MDC, so "no larger than", not "smaller than".
    static let withinNoiseBody = "The differences between these two sessions are within noise: each one is no larger than the smallest real change for that measurement."
    static let forExample = "For example: "
    static let keepGoing = "Keep going, and film again the same way in a few weeks."

    static let noVerdictHeadline = "Not enough to go on"
    static let noVerdictBody = "Neither session gave confident enough measurements to say what changed."

    static let worthKnowing = "Worth knowing: "
    static let someWithoutVerdict = "Some measurements have no verdict, either for lack of confidence in one of the sessions or for lack of a value."
}
