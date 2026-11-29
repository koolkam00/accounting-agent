import Analytics
import Core
import XCTest

final class AnalyticsEventTests: XCTestCase {
    /// One sample per case with the name it must keep. Names are part of the local log's file format.
    private let pinnedNames: [(event: AnalyticsEvent, name: String)] = [
        (.appOpened, "app_opened"),
        (.onboardingCompleted, "onboarding_completed"),
        (.captureStarted(view: .side, environment: .outdoor), "capture_started"),
        (.captureGateBlocked, "capture_gate_blocked"),
        (.captureCompleted, "capture_completed"),
        (.captureAbandoned, "capture_abandoned"),
        (.analysisCompleted(durationBucket: .under5Seconds), "analysis_completed"),
        (.analysisRefused(.noRunnerDetected), "analysis_refused"),
        (.resultViewed(detailed: false), "result_viewed"),
        (.metricDetailOpened(.cadence), "metric_detail_opened"),
        (.compareViewed(comparable: true), "compare_viewed"),
        (.driftViewed, "drift_viewed"),
        (.drillOpened, "drill_opened"),
        (.shareCardCreated, "share_card_created"),
        (.paywallShown(trigger: .settings), "paywall_shown"),
        (.purchaseCompleted, "purchase_completed"),
        (.exportRequested, "export_requested"),
        (.deleteAllCompleted, "delete_all_completed"),
    ]

    func testEveryCaseHasItsStableName() {
        for (event, name) in pinnedNames {
            XCTAssertEqual(event.name, name)
            XCTAssertEqual(event.kind.rawValue, name)
        }
        XCTAssertEqual(Set(pinnedNames.map(\.event.kind)), Set(AnalyticsEvent.Kind.allCases),
                       "a case was added without pinning its name here")
        XCTAssertEqual(pinnedNames.count, AnalyticsEvent.Kind.allCases.count)
        XCTAssertEqual(pinnedNames.map(\.name), AnalyticsEvent.Kind.allCases.map(\.rawValue), "declaration order")
    }

    func testNamesAreUniqueLowercaseSnakeCase() {
        let names = AnalyticsEvent.Kind.allCases.map(\.rawValue)
        XCTAssertEqual(Set(names).count, names.count)
        for name in names {
            XCTAssertNotNil(name.range(of: "^[a-z]+(_[a-z]+)*$", options: .regularExpression), name)
        }
    }

    func testNameDoesNotDependOnThePayload() {
        for kind in AnalyticsEvent.Kind.allCases {
            let events = AnalyticsEvent.events(of: kind)
            XCTAssertFalse(events.isEmpty, "\(kind) has no events")
            for event in events {
                XCTAssertEqual(event.kind, kind)
                XCTAssertEqual(event.name, kind.rawValue)
            }
        }
    }

    func testAllCasesIsEveryPayloadCombinationOfEveryCaseExactlyOnce() {
        let all = AnalyticsEvent.allCases
        XCTAssertEqual(Set(all).count, all.count, "duplicates")
        XCTAssertEqual(Set(all.map(\.kind)), Set(AnalyticsEvent.Kind.allCases))

        func count(_ kind: AnalyticsEvent.Kind) -> Int { all.filter { $0.kind == kind }.count }
        XCTAssertEqual(count(.captureStarted), CameraView.allCases.count * CaptureEnvironment.allCases.count)
        XCTAssertEqual(count(.analysisCompleted), AnalysisDurationBucket.allCases.count)
        XCTAssertEqual(count(.analysisRefused), RefusalReason.allCases.count)
        XCTAssertEqual(count(.resultViewed), 2)
        XCTAssertEqual(count(.metricDetailOpened), MetricID.allCases.count)
        XCTAssertEqual(count(.compareViewed), 2)
        XCTAssertEqual(count(.paywallShown), AnalyticsPaywallTrigger.allCases.count)
        let withPayload: Set<AnalyticsEvent.Kind> = [.captureStarted, .analysisCompleted, .analysisRefused, .resultViewed,
                                                     .metricDetailOpened, .compareViewed, .paywallShown]
        for kind in AnalyticsEvent.Kind.allCases where !withPayload.contains(kind) {
            XCTAssertEqual(count(kind), 1, "\(kind)")
        }

        // Every value of every payload type is reachable.
        XCTAssertEqual(Set(all.compactMap { event -> MetricID? in
            if case let .metricDetailOpened(metric) = event { return metric }
            return nil
        }), Set(MetricID.allCases))
        XCTAssertEqual(Set(all.compactMap { event -> RefusalReason? in
            if case let .analysisRefused(reason) = event { return reason }
            return nil
        }), Set(RefusalReason.allCases))
        XCTAssertTrue(all.contains(.captureStarted(view: .rear, environment: .treadmill)))
        XCTAssertTrue(all.contains(.resultViewed(detailed: true)))
        XCTAssertTrue(all.contains(.resultViewed(detailed: false)))
        XCTAssertTrue(all.contains(.compareViewed(comparable: true)))
        XCTAssertTrue(all.contains(.compareViewed(comparable: false)))
    }

    func testARefusalWithSeveralReasonsBecomesOneEventPerReasonInOrder() {
        let refusal = AnalysisRefusal(reasons: [.tooFewSteps, .runnerTooSmall, .frameRateTooLow])
        XCTAssertEqual(AnalyticsEvent.refusals(for: refusal),
                       [.analysisRefused(.tooFewSteps), .analysisRefused(.runnerTooSmall), .analysisRefused(.frameRateTooLow)])
        XCTAssertEqual(AnalyticsEvent.refusals(for: AnalysisRefusal(reasons: [])), [])
    }

    /// Contract A.11 copy rules. Names and tokens are not copy, but the runner can read them in the local log.
    func testNamesAndPayloadTokensPassTheCopyLint() {
        var tokens = AnalyticsEvent.Kind.allCases.map(\.rawValue)
        tokens += AnalysisDurationBucket.allCases.map(\.rawValue)
        tokens += AnalyticsPaywallTrigger.allCases.map(\.rawValue)
        for token in tokens {
            let spaced = token.replacingOccurrences(of: "_", with: " ")
            XCTAssertEqual(CopySafety.violations(in: token), [], token)
            XCTAssertEqual(CopySafety.violations(in: spaced), [], spaced)
        }
    }

    func testPayloadEnumsOfThisPackageKeepTheirTokens() {
        XCTAssertEqual(AnalysisDurationBucket.allCases.map(\.rawValue),
                       ["under5s", "5to15s", "15to30s", "30to60s", "60to120s", "120sOrMore"])
        XCTAssertEqual(AnalyticsPaywallTrigger.allCases.map(\.rawValue),
                       ["formDrift", "raceReport", "freshVsTired", "drillLibrary", "trainingPlan",
                        "shareCardCustomisation", "settings", "other"])
    }

    /// Hard constraint: "The paywall never appears before the first result or during capture."
    func testNoPaywallTriggerNamesCaptureOrOnboarding() {
        for trigger in AnalyticsPaywallTrigger.allCases {
            let token = trigger.rawValue.lowercased()
            for banned in ["capture", "record", "onboard", "camera", "launch", "calibrat"] {
                XCTAssertFalse(token.contains(banned), "\(trigger) suggests a paywall where none may appear")
            }
        }
    }
}
