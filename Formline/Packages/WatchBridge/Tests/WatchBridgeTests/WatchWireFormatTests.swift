import Foundation
import WatchBridge
import XCTest

/// The wire form, pinned byte for byte. The iPhone app and the Watch app are separate binaries that must read
/// each other's envelopes, so a change that fails here needs a new schema version, not a new expected string.
final class WatchWireFormatTests: XCTestCase {
    private func wire(_ message: WatchMessage) throws -> String {
        let envelope = WatchEnvelope(id: Fixtures.id, sentAt: Fixtures.sentAt, message: message)
        return String(decoding: try envelope.encodedData(), as: UTF8.self)
    }

    private static let head = #"{"id":"11111111-2222-3333-4444-555555555555","message":"#
    private static let tail = #","schemaVersion":1,"sentAt":700000000.5}"#

    func testRemoteCommandWireForm() throws {
        XCTAssertEqual(try wire(.remoteCommand(.arm)), Self.head + #"{"command":"arm","kind":"remoteCommand"}"# + Self.tail)
        XCTAssertEqual(try wire(.remoteCommand(.start)), Self.head + #"{"command":"start","kind":"remoteCommand"}"# + Self.tail)
        XCTAssertEqual(try wire(.remoteCommand(.stop)), Self.head + #"{"command":"stop","kind":"remoteCommand"}"# + Self.tail)
        XCTAssertEqual(try wire(.remoteCommand(.cancel)), Self.head + #"{"command":"cancel","kind":"remoteCommand"}"# + Self.tail)
    }

    func testCaptureStateWireForm() throws {
        let blocked = WatchCaptureState(phase: .setup, readiness: WatchReadinessSummary(
            isReady: false, passedCheckCount: 4, totalCheckCount: 6, blockingCheckIDs: ["level", "distance"]))
        XCTAssertEqual(
            try wire(.captureState(blocked)),
            Self.head
                + #"{"kind":"captureState","state":{"phase":"setup","readiness":"#
                + #"{"blockingCheckIDs":["level","distance"],"isReady":false,"passedCheckCount":4,"totalCheckCount":6}}}"#
                + Self.tail
        )
        let ready = WatchCaptureState(phase: .armed, readiness: WatchReadinessSummary(isReady: true, passedCheckCount: 6, totalCheckCount: 6))
        XCTAssertEqual(
            try wire(.captureState(ready)),
            Self.head
                + #"{"kind":"captureState","state":{"phase":"armed","readiness":"#
                + #"{"blockingCheckIDs":[],"isReady":true,"passedCheckCount":6,"totalCheckCount":6}}}"#
                + Self.tail
        )
        XCTAssertEqual(
            try wire(.captureState(.inactive)),
            Self.head
                + #"{"kind":"captureState","state":{"phase":"inactive","readiness":"#
                + #"{"blockingCheckIDs":[],"isReady":false,"passedCheckCount":0,"totalCheckCount":0}}}"#
                + Self.tail
        )
    }

    func testCheckpointWireForm() throws {
        XCTAssertEqual(try wire(.checkpoint(.recordingStarted)),
                       Self.head + #"{"checkpoint":"recordingStarted","kind":"checkpoint"}"# + Self.tail)
        XCTAssertEqual(try wire(.checkpoint(.formCheck)), Self.head + #"{"checkpoint":"formCheck","kind":"checkpoint"}"# + Self.tail)
    }

    func testLiveFormWireForm() throws {
        let full = LiveFormSample(cadenceStepsPerMinute: 172, groundContactTimeMilliseconds: 238.5, verticalOscillationCentimeters: 8.4)
        XCTAssertEqual(
            try wire(.liveForm(full)),
            Self.head
                + #"{"kind":"liveForm","sample":{"cadenceStepsPerMinute":172,"groundContactTimeMilliseconds":238.5,"verticalOscillationCentimeters":8.4}}"#
                + Self.tail
        )
    }

    /// "each optional": a missing value has no key. There is never a null, which a property list cannot hold.
    func testMissingLiveFormValuesHaveNoKeyAndThereIsNeverANull() throws {
        XCTAssertEqual(try wire(.liveForm(LiveFormSample(cadenceStepsPerMinute: 172))),
                       Self.head + #"{"kind":"liveForm","sample":{"cadenceStepsPerMinute":172}}"# + Self.tail)
        XCTAssertEqual(try wire(.liveForm(LiveFormSample(verticalOscillationCentimeters: 8.4))),
                       Self.head + #"{"kind":"liveForm","sample":{"verticalOscillationCentimeters":8.4}}"# + Self.tail)
        XCTAssertEqual(try wire(.liveForm(.empty)), Self.head + #"{"kind":"liveForm","sample":{}}"# + Self.tail)
        for envelope in Fixtures.everyEnvelope {
            let text = String(decoding: try envelope.encodedData(), as: UTF8.self)
            XCTAssertNil(text.range(of: "null"), text)
        }
    }

    func testThePinnedStringsDecodeToTheSameEnvelopes() {
        let text = Self.head + #"{"command":"start","kind":"remoteCommand"}"# + Self.tail
        XCTAssertDecoded(Outcomes.decoding(json: text), WatchEnvelope(id: Fixtures.id, sentAt: Fixtures.sentAt, message: .remoteCommand(.start)))
        XCTAssertEqual(Fixtures.json(), text, "the fixture used by the refusal tests is the pinned form")
    }

    /// Key order and white space are not part of the form: any JSON with the same fields is the same envelope.
    func testKeyOrderAndWhiteSpaceDoNotMatter() {
        let text = """
        {
          "sentAt" : 700000000.5,
          "schemaVersion" : 1,
          "message" : { "kind" : "checkpoint", "checkpoint" : "armed" },
          "id" : "11111111-2222-3333-4444-555555555555"
        }
        """
        XCTAssertDecoded(Outcomes.decoding(json: text), WatchEnvelope(id: Fixtures.id, sentAt: Fixtures.sentAt, message: .checkpoint(.armed)))
    }

    // MARK: Tokens

    /// Raw values are wire tokens. Renaming a case in Swift must not rename its token.
    func testTheTokensOfEveryEnumAreStable() {
        XCTAssertEqual(WatchMessage.Kind.allCases.map(\.rawValue), ["remoteCommand", "captureState", "checkpoint", "liveForm"])
        XCTAssertEqual(WatchRemoteCommand.allCases.map(\.rawValue), ["arm", "start", "stop", "cancel"])
        XCTAssertEqual(WatchCapturePhase.allCases.map(\.rawValue),
                       ["inactive", "setup", "checking", "calibrating", "armed", "recording", "reviewing", "cancelled", "failed"])
        XCTAssertEqual(WatchCheckpointKind.allCases.map(\.rawValue),
                       ["calibrationComplete", "armed", "recordingStarted", "recordingStopped", "captureCancelled", "analysisFinished", "formCheck"])
    }

    func testTheKindOfAMessageMatchesItsCase() {
        XCTAssertEqual(WatchMessage.remoteCommand(.arm).kind, .remoteCommand)
        XCTAssertEqual(WatchMessage.captureState(.inactive).kind, .captureState)
        XCTAssertEqual(WatchMessage.checkpoint(.armed).kind, .checkpoint)
        XCTAssertEqual(WatchMessage.liveForm(.empty).kind, .liveForm)
    }
}
