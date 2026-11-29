import XCTest
@testable import Entitlements

/// Spec §1, Guideline 3.1.2: "The paywall never appears before the first result or during capture."
/// Contract C5: "paywall never before first result or during capture".
///
/// `PaywallPolicyTests` compares `decide` with a formula. These tests come at it from the other side: they search
/// for a counter-example, replay whole app sessions against a reference model, and check that the search itself
/// covers every input the policy has.
final class PaywallPolicySafetyTests: XCTestCase {
    private func everyContext() -> [PaywallContext] {
        var contexts: [PaywallContext] = []
        for seen in [false, true] {
            for capture in [false, true] {
                for analysis in [false, true] {
                    for trigger in ReviewTriggers.all {
                        contexts.append(PaywallContext(hasSeenFirstResult: seen, isCaptureInProgress: capture,
                                                       isAnalysisInProgress: analysis, trigger: trigger))
                    }
                }
            }
        }
        return contexts
    }

    // MARK: The search

    /// "The paywall never appears before the first result or during capture" (and never during analysis): look
    /// for ANY context that is presentable while one of those holds. There must be none.
    func testNoPathPresentsThePaywallBeforeTheFirstResultOrDuringCaptureOrAnalysis() {
        let contexts = everyContext()
        XCTAssertEqual(contexts.count, 8 * (AppFeature.allCases.count + 1 + AutomaticPaywallTrigger.allCases.count))
        var presentable = 0
        for context in contexts {
            let decision = PaywallPolicy.decide(context)
            guard decision.isPresentable else { continue }
            presentable += 1
            XCTAssertTrue(context.hasSeenFirstResult, "presented before the first result: \(context)")
            XCTAssertFalse(context.isCaptureInProgress, "presented during capture: \(context)")
            XCTAssertFalse(context.isAnalysisInProgress, "presented during analysis: \(context)")
            XCTAssertTrue(context.trigger.isUserInitiated, "presented without the runner asking: \(context)")
            if case .proFeatureTapped(let feature) = context.trigger {
                XCTAssertNotNil(ProFeature(feature), "presented for a free feature: \(context)")
            }
        }
        // The search is not vacuous: the paywall can be reached, by the ten Pro features and the Settings row.
        XCTAssertEqual(presentable, ProFeature.allCases.count + 1)
    }

    /// The search above is only exhaustive if it enumerates every input. This fails when `PaywallContext` gains
    /// a stored property, so that whoever adds one also adds it to `everyContext()`.
    func testTheSearchCoversEveryInputOfTheContext() {
        let context = PaywallContext(hasSeenFirstResult: true, isCaptureInProgress: false,
                                     isAnalysisInProgress: false, trigger: .seeProTappedInSettings)
        let labels = Mirror(reflecting: context).children.compactMap(\.label)
        XCTAssertEqual(labels, ["hasSeenFirstResult", "isCaptureInProgress", "isAnalysisInProgress", "trigger"])
        // Three Booleans and the trigger: 2 × 2 × 2 states for each trigger.
        XCTAssertEqual(Set(ReviewTriggers.all).count, ReviewTriggers.all.count)
        XCTAssertEqual(Set(ReviewTriggers.all.map(ReviewTriggers.exhaustivenessCheck)), ["feature", "settings", "automatic"])
    }

    /// Every refusal reason is given exactly when its condition holds, so a refused paywall always says why and
    /// a presentable one has nothing held against it.
    func testEachRefusalAppearsExactlyWhenItsConditionHolds() {
        for context in everyContext() {
            let refusals = PaywallPolicy.decide(context).refusals
            XCTAssertEqual(refusals.contains(.beforeFirstResult), !context.hasSeenFirstResult, "\(context)")
            XCTAssertEqual(refusals.contains(.captureInProgress), context.isCaptureInProgress, "\(context)")
            XCTAssertEqual(refusals.contains(.analysisInProgress), context.isAnalysisInProgress, "\(context)")
            var isAutomatic = false
            var isFreeTap = false
            switch context.trigger {
            case .automatic: isAutomatic = true
            case .proFeatureTapped(let feature): isFreeTap = ProFeature(feature) == nil
            case .seeProTappedInSettings: break
            }
            XCTAssertEqual(refusals.contains(.notUserInitiated), isAutomatic, "\(context)")
            XCTAssertEqual(refusals.contains(.featureIsFree), isFreeTap, "\(context)")
            XCTAssertEqual(Set(refusals).count, refusals.count, "no reason is repeated")
            XCTAssertEqual(PaywallPolicy.decide(context).isPresentable, refusals.isEmpty, "\(context)")
        }
    }

    /// Making the situation worse can never unlock the paywall: from any refused context, un-seeing the first
    /// result, starting a capture or starting an analysis still gives a refusal.
    func testMakingThingsWorseNeverUnlocksThePaywall() {
        for context in everyContext() where !PaywallPolicy.decide(context).isPresentable {
            var unseen = context
            unseen.hasSeenFirstResult = false
            var capturing = context
            capturing.isCaptureInProgress = true
            var analysing = context
            analysing.isAnalysisInProgress = true
            for worse in [unseen, capturing, analysing] {
                XCTAssertFalse(PaywallPolicy.decide(worse).isPresentable, "\(context) → \(worse)")
            }
        }
    }

    /// A decision that carries no reasons is still a refusal: only `.present` shows the paywall.
    func testADecisionWithoutReasonsIsStillNotPresentable() {
        XCTAssertFalse(PaywallDecision.doNotPresent([]).isPresentable)
        XCTAssertTrue(PaywallDecision.present.isPresentable)
        XCTAssertEqual(PaywallDecision.present.refusals, [])
    }

    // MARK: Whole sessions

    /// What the app is doing, kept by the test itself.
    private struct SessionModel {
        var hasSeenFirstResult = false
        var isCapturing = false
        var isAnalysing = false
    }

    private enum SessionEvent: CaseIterable {
        case openCapture, closeCapture, startAnalysis, finishAnalysisAndShowResult, cancelAnalysis
        case tapFeature, tapSeePro, automaticTrigger
    }

    /// Replays 300 random app sessions of 200 events each. At every event the app asks the policy; whenever the
    /// answer is "present", the session must be past its first result with no capture and no analysis running.
    func testRandomSessionsNeverShowThePaywallEarlyOrOverCaptureOrAnalysis() {
        var random = ReviewRandom(seed: 0x00F0_4311_2E5A)
        var presented = 0
        var presentedBeforeAnyResult = 0
        var refusedBeforeAnyResult = 0
        var refusedWhileBusy = 0
        for _ in 0..<300 {
            var model = SessionModel()
            for _ in 0..<200 {
                var trigger: PaywallTrigger?
                switch random.pick(SessionEvent.allCases) {
                case .openCapture:
                    model.isCapturing = true
                case .closeCapture:
                    model.isCapturing = false
                case .startAnalysis:
                    model.isAnalysing = true
                    trigger = .automatic(.sessionSaved)
                case .finishAnalysisAndShowResult:
                    guard model.isAnalysing else { break }
                    model.isAnalysing = false
                    // The result is on screen, which is itself an (automatic) occasion that must be refused.
                    model.hasSeenFirstResult = true
                    trigger = .automatic(.resultShown)
                case .cancelAnalysis:
                    model.isAnalysing = false
                case .tapFeature:
                    trigger = .proFeatureTapped(random.pick(AppFeature.allCases))
                case .tapSeePro:
                    trigger = .seeProTappedInSettings
                case .automaticTrigger:
                    trigger = .automatic(random.pick(AutomaticPaywallTrigger.allCases))
                }
                guard let trigger else { continue }
                let decision = PaywallPolicy.decide(PaywallContext(
                    hasSeenFirstResult: model.hasSeenFirstResult,
                    isCaptureInProgress: model.isCapturing,
                    isAnalysisInProgress: model.isAnalysing,
                    trigger: trigger
                ))
                if decision.isPresentable {
                    presented += 1
                    if !model.hasSeenFirstResult { presentedBeforeAnyResult += 1 }
                    XCTAssertFalse(model.isCapturing, "paywall over the capture flow")
                    XCTAssertFalse(model.isAnalysing, "paywall over an analysis")
                    XCTAssertTrue(trigger.isUserInitiated)
                } else {
                    if !model.hasSeenFirstResult { refusedBeforeAnyResult += 1 }
                    if model.isCapturing || model.isAnalysing { refusedWhileBusy += 1 }
                }
            }
        }
        XCTAssertEqual(presentedBeforeAnyResult, 0)
        // The walk really did reach all three situations.
        XCTAssertGreaterThan(presented, 100)
        XCTAssertGreaterThan(refusedBeforeAnyResult, 100)
        XCTAssertGreaterThan(refusedWhileBusy, 100)
    }
}
