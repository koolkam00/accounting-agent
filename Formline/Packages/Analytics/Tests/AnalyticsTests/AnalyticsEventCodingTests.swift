import Analytics
import Core
import XCTest

final class AnalyticsEventCodingTests: XCTestCase {
    private func json(_ event: AnalyticsEvent) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return String(decoding: try encoder.encode(event), as: UTF8.self)
    }

    private func decode(_ text: String) throws -> AnalyticsEvent {
        try JSONDecoder().decode(AnalyticsEvent.self, from: Data(text.utf8))
    }

    func testEveryPossibleEventSurvivesAJSONRoundTrip() throws {
        for event in AnalyticsEvent.allCases {
            XCTAssertEqual(try decode(try json(event)), event)
        }
    }

    func testFlatJSONFormIsPinned() throws {
        XCTAssertEqual(try json(.appOpened), #"{"name":"app_opened"}"#)
        XCTAssertEqual(try json(.captureStarted(view: .side, environment: .treadmill)),
                       #"{"environment":"treadmill","name":"capture_started","view":"side"}"#)
        XCTAssertEqual(try json(.analysisCompleted(durationBucket: .from5To15Seconds)),
                       #"{"durationBucket":"5to15s","name":"analysis_completed"}"#)
        XCTAssertEqual(try json(.analysisRefused(.tooFewSteps)), #"{"name":"analysis_refused","reason":"tooFewSteps"}"#)
        XCTAssertEqual(try json(.resultViewed(detailed: true)), #"{"detailed":true,"name":"result_viewed"}"#)
        XCTAssertEqual(try json(.metricDetailOpened(.verticalRatio)), #"{"metric":"S7.ratio","name":"metric_detail_opened"}"#)
        XCTAssertEqual(try json(.compareViewed(comparable: false)), #"{"comparable":false,"name":"compare_viewed"}"#)
        XCTAssertEqual(try json(.paywallShown(trigger: .formDrift)), #"{"name":"paywall_shown","trigger":"formDrift"}"#)
    }

    /// Contract C3: "Events carry no free text, no metric values, no identifiers beyond an event name + small enums."
    /// What is written is a flat object whose values are `true`, `false`, or a token from a closed set.
    func testEncodedEventsHoldOnlyTheNameAndClosedSetTokens() throws {
        var tokens = Set(AnalyticsEvent.Kind.allCases.map(\.rawValue))
        tokens.formUnion(CameraView.allCases.map(\.rawValue))
        tokens.formUnion(CaptureEnvironment.allCases.map(\.rawValue))
        tokens.formUnion(AnalysisDurationBucket.allCases.map(\.rawValue))
        tokens.formUnion(RefusalReason.allCases.map(\.rawValue))
        tokens.formUnion(MetricID.allCases.map(\.rawValue))
        tokens.formUnion(AnalyticsPaywallTrigger.allCases.map(\.rawValue))
        let keys: Set<String> = ["name", "view", "environment", "durationBucket", "reason", "detailed", "metric", "comparable", "trigger"]
        let tokenOrFlag = #"("[A-Za-z0-9_.]+"|true|false)"#
        let flatObject = #"^\{"[A-Za-z]+":"# + tokenOrFlag + #"(,"[A-Za-z]+":"# + tokenOrFlag + #")*\}$"#

        for event in AnalyticsEvent.allCases {
            let text = try json(event)
            XCTAssertNotNil(text.range(of: flatObject, options: .regularExpression), "not a flat object of tokens and booleans: \(text)")
            let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
            XCTAssertTrue(Set(object.keys).isSubset(of: keys), text)
            XCTAssertLessThanOrEqual(object.count, 3, text)
            XCTAssertEqual(object["name"] as? String, event.name)
            for (key, value) in object {
                if let token = value as? String {
                    XCTAssertTrue(tokens.contains(token), "\(key) holds \(token), which is not a known token")
                }
            }
        }
    }

    func testUnknownNamesAndBadPayloadsDoNotDecode() {
        let rejected = [
            #"{}"#,
            #"{"name":"something_new"}"#,
            #"{"name":"App_Opened"}"#,
            #"{"name":"capture_started"}"#,
            #"{"name":"capture_started","view":"side"}"#,
            #"{"name":"capture_started","view":"top","environment":"outdoor"}"#,
            #"{"name":"analysis_completed","durationBucket":"12.4"}"#,
            #"{"name":"analysis_completed","durationBucket":12.4}"#,
            #"{"name":"analysis_refused","reason":"the runner was blurry"}"#,
            #"{"name":"result_viewed","detailed":"yes"}"#,
            #"{"name":"metric_detail_opened","metric":"S99"}"#,
            #"{"name":"metric_detail_opened","metric":172.5}"#,
            #"{"name":"paywall_shown","trigger":"capture"}"#,
            #"["app_opened"]"#,
            #""app_opened""#,
        ]
        for text in rejected {
            XCTAssertThrowsError(try decode(text), text)
        }
    }

    /// Free text cannot ride along on a decoded event: keys the event does not own are dropped.
    func testKeysTheEventDoesNotOwnAreDroppedOnDecode() throws {
        let event = try decode(#"{"name":"app_opened","note":"free text","view":"side","value":172.5}"#)
        XCTAssertEqual(event, .appOpened)
        XCTAssertEqual(try json(event), #"{"name":"app_opened"}"#)
    }
}
