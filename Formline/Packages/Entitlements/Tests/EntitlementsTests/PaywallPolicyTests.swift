import XCTest
@testable import Entitlements

/// Spec §1, Guideline 3.1.2: "The paywall never appears before the first result or during capture."
/// Task rule: "the paywall may be presented ONLY when the runner has seen their first result AND no capture is in
/// progress AND no analysis is in progress AND the trigger is user-initiated (tapping a Pro feature or "See Pro"
/// in Settings). There are no automatic interstitials."
final class PaywallPolicyTests: XCTestCase {
    private let userInitiated: [PaywallTrigger] = AppFeature.proFeatures.map { .proFeatureTapped($0) } + [.seeProTappedInSettings]
    private let automatic: [PaywallTrigger] = AutomaticPaywallTrigger.allCases.map { .automatic($0) }
    private let freeFeatureTaps: [PaywallTrigger] = AppFeature.freeFeatures.map { .proFeatureTapped($0) }

    private var allTriggers: [PaywallTrigger] { userInitiated + automatic + freeFeatureTaps }

    private func context(seen: Bool = true, capture: Bool = false, analysis: Bool = false,
                         trigger: PaywallTrigger = .seeProTappedInSettings) -> PaywallContext {
        PaywallContext(hasSeenFirstResult: seen, isCaptureInProgress: capture, isAnalysisInProgress: analysis, trigger: trigger)
    }

    // MARK: The full truth table

    func testFullTruthTable() {
        XCTAssertEqual(userInitiated.count, 11, "10 Pro features + See Pro")
        XCTAssertEqual(automatic.count, 7)
        var rows = 0
        var presentable = 0
        for seen in [false, true] {
            for capture in [false, true] {
                for analysis in [false, true] {
                    for trigger in allTriggers {
                        rows += 1
                        let decision = PaywallPolicy.decide(context(seen: seen, capture: capture, analysis: analysis, trigger: trigger))
                        let expected = seen && !capture && !analysis && userInitiated.contains(trigger)
                        XCTAssertEqual(decision.isPresentable, expected,
                                       "seen=\(seen) capture=\(capture) analysis=\(analysis) trigger=\(trigger)")
                        XCTAssertEqual(decision == .present, expected)
                        XCTAssertEqual(decision.refusals.isEmpty, expected)
                        if expected { presentable += 1 }
                    }
                }
            }
        }
        XCTAssertEqual(rows, 8 * allTriggers.count)
        // Only one of the eight state rows allows the paywall, and only for the user-initiated triggers.
        XCTAssertEqual(presentable, userInitiated.count)
    }

    // MARK: Each rule on its own

    /// "never before first result"
    func testNeverBeforeTheFirstResult() {
        for trigger in allTriggers {
            for capture in [false, true] {
                for analysis in [false, true] {
                    let decision = PaywallPolicy.decide(context(seen: false, capture: capture, analysis: analysis, trigger: trigger))
                    XCTAssertFalse(decision.isPresentable, "\(trigger)")
                    XCTAssertTrue(decision.refusals.contains(.beforeFirstResult))
                }
            }
        }
    }

    /// "never during capture"
    func testNeverDuringCapture() {
        for trigger in allTriggers {
            for seen in [false, true] {
                for analysis in [false, true] {
                    let decision = PaywallPolicy.decide(context(seen: seen, capture: true, analysis: analysis, trigger: trigger))
                    XCTAssertFalse(decision.isPresentable, "\(trigger)")
                    XCTAssertTrue(decision.refusals.contains(.captureInProgress))
                }
            }
        }
    }

    /// "never during analysis"
    func testNeverDuringAnalysis() {
        for trigger in allTriggers {
            for seen in [false, true] {
                for capture in [false, true] {
                    let decision = PaywallPolicy.decide(context(seen: seen, capture: capture, analysis: true, trigger: trigger))
                    XCTAssertFalse(decision.isPresentable, "\(trigger)")
                    XCTAssertTrue(decision.refusals.contains(.analysisInProgress))
                }
            }
        }
    }

    /// "never automatic": no automatic interstitials, even in the otherwise ideal state.
    func testNeverAutomatic() {
        for trigger in automatic {
            XCTAssertFalse(trigger.isUserInitiated)
            let decision = PaywallPolicy.decide(context(trigger: trigger))
            XCTAssertEqual(decision, .doNotPresent([.notUserInitiated]), "\(trigger)")
        }
    }

    func testEveryAutomaticTriggerIsCovered() {
        XCTAssertEqual(
            Set(AutomaticPaywallTrigger.allCases),
            [.appLaunch, .appBecameActive, .onboardingFinished, .resultShown, .sessionSaved, .historyOpened, .timer]
        )
    }

    func testPresentsForAUserTapAfterTheFirstResultWithNothingRunning() {
        for trigger in userInitiated {
            XCTAssertTrue(trigger.isUserInitiated)
            XCTAssertEqual(PaywallPolicy.decide(context(trigger: trigger)), .present, "\(trigger)")
        }
    }

    func testTappingAFreeFeatureNeverLeadsToThePaywall() {
        for trigger in freeFeatureTaps {
            XCTAssertEqual(PaywallPolicy.decide(context(trigger: trigger)), .doNotPresent([.featureIsFree]), "\(trigger)")
        }
    }

    // MARK: Refusal reasons

    func testAllReasonsAreReportedInAStableOrder() {
        let decision = PaywallPolicy.decide(context(seen: false, capture: true, analysis: true, trigger: .automatic(.appLaunch)))
        XCTAssertEqual(decision, .doNotPresent([.beforeFirstResult, .captureInProgress, .analysisInProgress, .notUserInitiated]))

        let freeTap = PaywallPolicy.decide(context(seen: false, capture: true, analysis: true, trigger: .proFeatureTapped(.capture)))
        XCTAssertEqual(freeTap.refusals, [.beforeFirstResult, .captureInProgress, .analysisInProgress, .featureIsFree])
    }

    func testSingleReasons() {
        XCTAssertEqual(PaywallPolicy.decide(context(seen: false)).refusals, [.beforeFirstResult])
        XCTAssertEqual(PaywallPolicy.decide(context(capture: true)).refusals, [.captureInProgress])
        XCTAssertEqual(PaywallPolicy.decide(context(analysis: true)).refusals, [.analysisInProgress])
        XCTAssertEqual(PaywallPolicy.decide(context()).refusals, [])
    }
}
