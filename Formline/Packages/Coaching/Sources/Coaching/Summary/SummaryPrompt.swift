import Foundation

/// What is sent to the on-device language model, and how its answer is merged back. Pure and testable.
///
/// The prompt is built only from the templated summary, so it contains nothing that is not already on screen:
/// no raw keypoints, no profile, no history. Only the paragraphs are rewritten; the headline and the caveats
/// always stay templated.
public struct SummaryPrompt: Sendable, Equatable {
    /// Standing instructions for the model: rewrite only, keep every number, add nothing.
    public static let instructions = """
        You rewrite a short running-form summary in a warm, plain voice for the runner it is about. \
        Keep every number and unit exactly as written. Do not add numbers, advice or claims that are not in the text. \
        Keep each confidence statement, such as "Medium confidence", in the same words. \
        Never mention a score or a rating. Say "associated with" where the text does. \
        Answer with two to four sentences of plain text and nothing else.
        """

    /// The templated summary the prompt is built from.
    public let templated: ResultSummary

    /// Creates the prompt for one templated summary.
    public init(templated: ResultSummary) {
        self.templated = templated
    }

    /// The text for the model: the templated paragraphs, one per line.
    public var prompt: String {
        "Rewrite this for the runner:\n" + templated.paragraphs.joined(separator: "\n")
    }

    /// The templated summary with its paragraphs replaced by `generated`, or `nil` when the text fails validation
    /// and the templated summary must be used as it is.
    public func merging(_ generated: String, validator: GeneratedSummaryValidator = GeneratedSummaryValidator()) -> ResultSummary? {
        guard validator.accepts(generated, groundedIn: templated.allStrings) else { return nil }
        let paragraphs = generated.split(whereSeparator: \.isNewline)
            .map { String($0).trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard !paragraphs.isEmpty else { return nil }
        return ResultSummary(headline: templated.headline, paragraphs: paragraphs, caveats: templated.caveats)
    }
}
