import Core
import XCTest
@testable import Coaching

final class SummaryProviderTests: XCTestCase {
    private let overstride = FocusTarget(metric: .footLandingDistance, direction: .aboveBand)

    func testTemplatedProviderReturnsTheComposersSummaries() async {
        let composer = SummaryComposer()
        let provider: any SummaryProviding = TemplatedSummaryProvider(composer: composer)
        let analysis = Fixture.analysis(focusedOn: [overstride])
        let result = await provider.resultSummary(for: analysis)
        XCTAssertEqual(result, composer.resultSummary(for: analysis))

        let comparison = Fixture.comparison([Fixture.change(.cadence, before: 160, after: 166, mdc: 3, verdict: .realChange)])
        let compared = await provider.comparisonSummary(for: comparison, focusMetrics: [.cadence])
        XCTAssertEqual(compared, composer.comparisonSummary(for: comparison, focusMetrics: [.cadence]))
    }

    /// Flag `foundationModelsSummaries` is off by default, and where the framework does not exist (Linux,
    /// older SDKs) the templated provider is the only one there is.
    func testFactoryGivesTheTemplatedProviderByDefault() {
        XCTAssertFalse(FeatureFlags.defaults.isEnabled(.foundationModelsSummaries))
        XCTAssertTrue(SummaryProviderFactory.make(flags: .defaults) is TemplatedSummaryProvider)
        #if !canImport(FoundationModels)
        let on = FeatureFlags.defaults.setting(.foundationModelsSummaries, to: true)
        XCTAssertTrue(SummaryProviderFactory.make(flags: on) is TemplatedSummaryProvider)
        #endif
    }

    // MARK: - What a language model would be sent

    /// "Prompt contains only values already on screen": it is built from the templated summary and nothing else.
    func testPromptContainsOnlyTheTemplatedText() {
        let analysis = Fixture.analysis(focusedOn: [overstride], tier: .medium, warnings: [.importedClip])
        let templated = SummaryComposer().resultSummary(for: analysis)
        let request = SummaryPrompt(templated: templated)
        XCTAssertEqual(request.prompt, "Rewrite this for the runner:\n" + templated.paragraphs.joined(separator: "\n"))
        let onScreen = Set(templated.allStrings.flatMap(GeneratedSummaryValidator.numbers(in:)))
        XCTAssertTrue(Set(GeneratedSummaryValidator.numbers(in: request.prompt)).isSubset(of: onScreen))
        XCTAssertFalse(request.prompt.contains(analysis.id.uuidString))
        XCTAssertTrue(CopySafety.isClean(SummaryPrompt.instructions))
    }

    // MARK: - What a language model may say

    private var templated: ResultSummary {
        SummaryComposer().resultSummary(for: Fixture.analysis(focusedOn: [overstride], tier: .medium, warnings: [.importedClip]))
    }

    func testAFaithfulRewriteIsAcceptedAndKeepsHeadlineAndCaveats() throws {
        let rewrite = "Your foot is landing 31% leg length ahead of your hips (medium confidence), a bit further than is typical for runners at your pace.\nTry landing a little closer to under your hips, and film again in three weeks."
        let merged = try XCTUnwrap(SummaryPrompt(templated: templated).merging(rewrite))
        XCTAssertEqual(merged.headline, templated.headline, "the headline is never rewritten")
        XCTAssertEqual(merged.caveats, templated.caveats, "caveats are never rewritten")
        XCTAssertEqual(merged.paragraphs.count, 2)
        XCTAssertTrue(merged.paragraphs[0].contains("31% leg length"))
    }

    /// "Output must pass `CopySafety` or the templated summary is used instead."
    func testUnsafeOrUngroundedOutputIsRejected() {
        let request = SummaryPrompt(templated: templated)
        let rejected: [(String, GeneratedSummaryValidator.Rejection)] = [
            ("Landing far ahead of your hips causes knee trouble, so shorten your reach.", .unsafeCopy),
            ("This will help prevent injury if you keep at it.", .unsafeCopy),
            ("We can diagnose an overstride here.", .unsafeCopy),
            ("Your form score is good and your stride is healthy.", .unsafeCopy),
            ("Switch to a forefoot strike to land closer.", .unsafeCopy),
            ("Your foot lands 35% leg length ahead of your hips.", .inventedNumber),
            ("Aim for 180 steps per minute.", .inventedNumber),
            ("   \n ", .empty),
            (String(repeating: "Land closer to under your hips. ", count: 40), .tooLong),
        ]
        let validator = GeneratedSummaryValidator()
        for (text, reason) in rejected {
            XCTAssertTrue(validator.rejections(for: text, groundedIn: templated.allStrings).contains(reason), "\(reason): \(text)")
            XCTAssertNil(request.merging(text), text)
        }
        XCTAssertEqual(validator.rejections(for: "Land a little closer to under your hips. Medium confidence.", groundedIn: templated.allStrings), [])
    }

    func testNumbersAreReadAsWritten() {
        XCTAssertEqual(GeneratedSummaryValidator.numbers(in: "Aim for 168–176 steps, bounce 8,4 cm, lean 7.5°"), ["168", "176", "8.4", "7.5"])
        XCTAssertEqual(GeneratedSummaryValidator.numbers(in: "nothing here"), [])
        XCTAssertTrue(GeneratedSummaryValidator().accepts("Bounce 8,4 cm.", groundedIn: ["Bounce: 8.4 cm"]))
    }
}
