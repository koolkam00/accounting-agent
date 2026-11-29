// Compiled only where the FoundationModels framework exists (iOS 26 SDK or later). Not built on Linux.
// API checked against Apple's documentation for FoundationModels:
//   SystemLanguageModel.default / .availability            (the on-device model)
//   LanguageModelSession(model:tools:instructions:)        (instructions: String?)
//   LanguageModelSession.respond(to:options:) -> Response<String>, `.content`
//   GenerationOptions().temperature / .maximumResponseTokens
#if canImport(FoundationModels) && os(iOS)
import Core
import FoundationModels

/// Rewrites the templated result summary with the on-device system language model.
///
/// On-device only: it always uses `SystemLanguageModel.default` and never a server-backed model. The prompt
/// holds only the templated text already on screen. The answer must pass `GeneratedSummaryValidator`
/// (`CopySafety`, the coaching copy rules, no new numbers, the same confidence statements); otherwise the
/// templated summary is returned.
/// Comparison summaries are always templated, because verdict wording must not drift.
@available(iOS 26.0, *)
public struct FoundationModelsSummarizer: SummaryProviding {
    private let templated: TemplatedSummaryProvider
    private let flags: FeatureFlags
    private let validator: GeneratedSummaryValidator

    /// Creates the summarizer.
    ///
    /// - Parameters:
    ///   - composer: Writes the templated text that is rewritten, and every fallback.
    ///   - flags: The model is used only while `foundationModelsSummaries` is on.
    ///   - validator: Decides whether generated text may be shown.
    public init(composer: SummaryComposer = SummaryComposer(), flags: FeatureFlags,
                validator: GeneratedSummaryValidator = GeneratedSummaryValidator()) {
        self.templated = TemplatedSummaryProvider(composer: composer)
        self.flags = flags
        self.validator = validator
    }

    /// The templated summary with its paragraphs rewritten by the on-device model, or the templated summary
    /// unchanged when the flag is off, the model is unavailable, generation fails or the text fails validation.
    public func resultSummary(for analysis: SessionAnalysis) async -> ResultSummary {
        let fallback = await templated.resultSummary(for: analysis)
        guard flags.isEnabled(.foundationModelsSummaries) else { return fallback }
        let model = SystemLanguageModel.default
        guard case .available = model.availability else { return fallback }

        let request = SummaryPrompt(templated: fallback)
        do {
            let session = LanguageModelSession(model: model, instructions: SummaryPrompt.instructions)
            var options = GenerationOptions()
            options.temperature = 0.2
            options.maximumResponseTokens = 220
            let response = try await session.respond(to: request.prompt, options: options)
            return request.merging(response.content, validator: validator) ?? fallback
        } catch {
            return fallback
        }
    }

    /// Always the templated comparison summary.
    public func comparisonSummary(for comparison: SessionComparison, focusMetrics: [MetricID]) async -> ComparisonSummary {
        await templated.comparisonSummary(for: comparison, focusMetrics: focusMetrics)
    }
}
#endif
