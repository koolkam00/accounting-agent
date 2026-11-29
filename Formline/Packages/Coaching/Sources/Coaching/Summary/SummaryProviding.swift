import Core

/// Writes the plain-language summaries. Asynchronous so an on-device language model can sit behind it;
/// implementations never use the network and never fail (they fall back to the templated text).
public protocol SummaryProviding: Sendable {
    /// The summary shown with a result.
    func resultSummary(for analysis: SessionAnalysis) async -> ResultSummary
    /// The summary shown when two sessions are compared.
    /// - Parameter focusMetrics: The Focus of the earlier session, quoted first when it has a verdict.
    func comparisonSummary(for comparison: SessionComparison, focusMetrics: [MetricID]) async -> ComparisonSummary
}

extension SummaryProviding {
    /// A comparison summary with no earlier Focus to lead with.
    public func comparisonSummary(for comparison: SessionComparison) async -> ComparisonSummary {
        await comparisonSummary(for: comparison, focusMetrics: [])
    }
}

/// The default provider: pure templates from `SummaryComposer`.
public struct TemplatedSummaryProvider: SummaryProviding {
    /// Writes every summary.
    public let composer: SummaryComposer

    /// Creates the provider.
    public init(composer: SummaryComposer = SummaryComposer()) {
        self.composer = composer
    }

    /// The composer's result summary.
    public func resultSummary(for analysis: SessionAnalysis) async -> ResultSummary {
        composer.resultSummary(for: analysis)
    }

    /// The composer's comparison summary.
    public func comparisonSummary(for comparison: SessionComparison, focusMetrics: [MetricID]) async -> ComparisonSummary {
        composer.comparisonSummary(for: comparison, focusMetrics: focusMetrics)
    }
}

/// Picks the summary provider for this device and these flags.
public enum SummaryProviderFactory {
    /// The on-device language model is used only when flag `foundationModelsSummaries` is on, the framework
    /// exists in the SDK, and the OS is new enough. Everything else gets the templated provider.
    public static func make(flags: FeatureFlags, composer: SummaryComposer = SummaryComposer()) -> any SummaryProviding {
        #if canImport(FoundationModels) && os(iOS)
        if flags.isEnabled(.foundationModelsSummaries), #available(iOS 26.0, *) {
            return FoundationModelsSummarizer(composer: composer, flags: flags)
        }
        #endif
        return TemplatedSummaryProvider(composer: composer)
    }
}
