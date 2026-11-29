import Core

extension SummaryComposer {
    /// The image share card for one session, as plain data.
    ///
    /// Up to four measurements, each with its confidence label: the Focus first, then the usual headline
    /// values. Only values at medium confidence or better appear; a card that travels without its context
    /// should not carry numbers the app itself is unsure of.
    public func shareCard(for analysis: SessionAnalysis, title: String = ShareCardContent.defaultTitle) -> ShareCardContent {
        let cueEngine = CueEngine(flags: flags)
        let focus: [(item: FocusItem, cue: Cue)] = analysis.focus.state == .priorities
            ? analysis.focus.items.prefix(FocusSelection.maximumItems).compactMap { item in
                cueEngine.cue(for: item, in: analysis).map { (item: item, cue: $0) }
            }
            : []

        var order = focus.map(\.item.metric)
        for metric in Self.displayOrder(for: analysis.capture.view) where !order.contains(metric) { order.append(metric) }
        let lines: [ShareCardMetricLine] = confidentValues(in: analysis, order: order)
            .prefix(ShareCardContent.maximumMetricLines)
            .compactMap { value in
                guard let number = value.value else { return nil }
                return ShareCardMetricLine(
                    metric: value.metric, name: text.name(for: value.metric), valueText: text.valueText(number, for: value.metric),
                    confidence: value.confidence.tier, confidenceLabel: text.confidenceLabel(for: value.confidence.tier))
            }

        let focusLine: String
        switch (analysis.focus.state, focus.first) {
        case (.priorities, let lead?):
            focusLine = SummaryCopy.focusPrefix + lead.cue.headline + (focus.count > 1 ? SummaryCopy.shareAlso + focus[1].cue.headline : "")
        case (.nothingStandsOut, _):
            focusLine = SummaryCopy.shareFocusNothing
        default:
            focusLine = SummaryCopy.shareFocusNotEnough
        }
        return ShareCardContent(title: title, date: analysis.capture.capturedAt, metricLines: lines, focusLine: focusLine)
    }
}
