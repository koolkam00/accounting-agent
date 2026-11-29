import Core
import Foundation
import WatchBridge
import XCTest

/// "Decoding an unknown schemaVersion or unknown message fails with a typed error, never a crash."
///
/// The typed part is checked by the compiler: `Outcomes` calls the decoders inside `do throws(WatchCodingError)`.
final class WatchEnvelopeRefusalTests: XCTestCase {
    // MARK: Unknown schema version

    func testAnUnknownSchemaVersionIsRefusedFromData() {
        for version in [0, 2, 3, 17, 1_000_000, -1, Int.max, Int.min] {
            XCTAssertRefused(Outcomes.decoding(json: Fixtures.json(schemaVersion: "\(version)")), .unsupportedSchemaVersion(version))
        }
    }

    func testAnUnknownSchemaVersionIsRefusedFromADictionary() {
        for version in [0, 2, 3, 17, 1_000_000, -1, Int.max, Int.min] {
            var dictionary = Fixtures.dictionary()
            dictionary["schemaVersion"] = version
            XCTAssertRefused(Outcomes.decoding(propertyList: dictionary), .unsupportedSchemaVersion(version))
        }
    }

    /// A layout this build does not know is not examined any further: whatever else the payload holds, the
    /// answer is the version, not a complaint about a field that the unknown layout may not even have.
    func testTheVersionIsJudgedBeforeAnythingElseIsRead() {
        let payloads = [
            #"{"schemaVersion":2}"#,
            #"{"schemaVersion":2,"payload":[1,2,3]}"#,
            #"{"schemaVersion":2,"id":17,"sentAt":"yesterday","message":null}"#,
            #"{"schemaVersion":2,"id":"11111111-2222-3333-4444-555555555555","sentAt":1,"message":{"kind":"somethingNew"}}"#,
            #"{"message":{"kind":"remoteCommand","command":"start"},"schemaVersion":2}"#,
        ]
        for payload in payloads {
            XCTAssertRefused(Outcomes.decoding(json: payload), .unsupportedSchemaVersion(2), payload)
        }
        XCTAssertRefused(Outcomes.decoding(propertyList: ["schemaVersion": 2, "payload": [1, 2, 3]]), .unsupportedSchemaVersion(2))
    }

    func testAMissingOrMistypedSchemaVersionIsMalformed() {
        XCTAssertRefused(Outcomes.decoding(json: "{}"), .malformed(path: "schemaVersion"))
        XCTAssertRefused(Outcomes.decoding(json: Fixtures.json(schemaVersion: #""1""#)), .malformed(path: "schemaVersion"))
        XCTAssertRefused(Outcomes.decoding(json: Fixtures.json(schemaVersion: "1.5")), .malformed(path: "schemaVersion"))
        XCTAssertRefused(Outcomes.decoding(json: Fixtures.json(schemaVersion: "true")), .malformed(path: "schemaVersion"))
        XCTAssertRefused(Outcomes.decoding(json: Fixtures.json(schemaVersion: "null")), .malformed(path: "schemaVersion"))
        XCTAssertRefused(Outcomes.decoding(json: Fixtures.json(schemaVersion: "[1]")), .malformed(path: "schemaVersion"))
        XCTAssertRefused(Outcomes.decoding(json: Fixtures.json(schemaVersion: "99999999999999999999999")), .malformed(path: "schemaVersion"))
        var dictionary = Fixtures.dictionary()
        dictionary["schemaVersion"] = nil
        XCTAssertRefused(Outcomes.decoding(propertyList: dictionary), .malformed(path: "schemaVersion"))
        dictionary["schemaVersion"] = "1"
        XCTAssertRefused(Outcomes.decoding(propertyList: dictionary), .malformed(path: "schemaVersion"))
    }

    // MARK: Unknown message

    func testAnUnknownMessageKindIsRefusedFromData() {
        for kind in ["pause", "RemoteCommand", "remote_command", "", "liveForm2", "🙂"] {
            let message = #"{"kind":"\#(kind)","command":"start"}"#
            XCTAssertRefused(Outcomes.decoding(json: Fixtures.json(message: message)), .unknownMessageKind(kind), kind)
        }
    }

    func testAnUnknownMessageKindIsRefusedFromADictionary() {
        let dictionary = Fixtures.dictionary(message: ["kind": "heartRate", "beatsPerMinute": 150])
        XCTAssertRefused(Outcomes.decoding(propertyList: dictionary), .unknownMessageKind("heartRate"))
    }

    func testAnUnknownCommandPhaseOrCheckpointIsRefusedAndNamesItsField() {
        XCTAssertRefused(
            Outcomes.decoding(json: Fixtures.json(message: #"{"kind":"remoteCommand","command":"pause"}"#)),
            .unknownValue(field: "message.command", value: "pause"))
        XCTAssertRefused(
            Outcomes.decoding(json: Fixtures.json(message: #"{"kind":"checkpoint","checkpoint":"halfway"}"#)),
            .unknownValue(field: "message.checkpoint", value: "halfway"))
        let state = #"{"kind":"captureState","state":{"phase":"paused","readiness":{"isReady":false,"passedCheckCount":0,"totalCheckCount":0}}}"#
        XCTAssertRefused(Outcomes.decoding(json: Fixtures.json(message: state)), .unknownValue(field: "message.state.phase", value: "paused"))
        XCTAssertRefused(
            Outcomes.decoding(propertyList: Fixtures.dictionary(message: ["kind": "remoteCommand", "command": "Start"])),
            .unknownValue(field: "message.command", value: "Start"))
    }

    func testATokenCarriedInAnErrorIsCutToSixtyFourCharacters() {
        let long = String(repeating: "x", count: 500)
        let cut = String(repeating: "x", count: 64)
        XCTAssertRefused(Outcomes.decoding(json: Fixtures.json(message: #"{"kind":"\#(long)"}"#)), .unknownMessageKind(cut))
        XCTAssertRefused(
            Outcomes.decoding(json: Fixtures.json(message: #"{"kind":"remoteCommand","command":"\#(long)"}"#)),
            .unknownValue(field: "message.command", value: cut))
    }

    /// A bare message decoded with a stock decoder throws the same typed errors.
    func testABareMessageThrowsTheSameErrors() {
        func failure(_ json: String) -> WatchCodingError? {
            do {
                _ = try JSONDecoder().decode(WatchMessage.self, from: Data(json.utf8))
                return nil
            } catch {
                return error as? WatchCodingError
            }
        }
        XCTAssertEqual(failure(#"{"kind":"pause"}"#), .unknownMessageKind("pause"))
        XCTAssertEqual(failure(#"{"kind":"remoteCommand","command":"pause"}"#), .unknownValue(field: "command", value: "pause"))
        XCTAssertEqual(failure(#"{"kind":"remoteCommand"}"#), .malformed(path: "command"))
        XCTAssertEqual(failure(#"{"command":"start"}"#), .malformed(path: "kind"))
        XCTAssertEqual(failure("[]"), .malformed(path: ""))
    }

    // MARK: Missing and mistyped fields

    func testEachMissingEnvelopeFieldIsNamed() {
        for key in ["schemaVersion", "id", "sentAt", "message"] {
            var dictionary = Fixtures.dictionary()
            dictionary[key] = nil
            XCTAssertRefused(Outcomes.decoding(propertyList: dictionary), .malformed(path: key), key)
        }
    }

    func testMalformedFieldsAreNamedByTheirPath() {
        let cases: [(message: String, path: String)] = [
            (#""start""#, "message"),
            ("[]", "message"),
            ("7", "message"),
            ("{}", "message.kind"),
            (#"{"kind":7}"#, "message.kind"),
            (#"{"kind":"remoteCommand"}"#, "message.command"),
            (#"{"kind":"remoteCommand","command":7}"#, "message.command"),
            (#"{"kind":"remoteCommand","command":["start"]}"#, "message.command"),
            (#"{"kind":"checkpoint"}"#, "message.checkpoint"),
            (#"{"kind":"checkpoint","command":"start"}"#, "message.checkpoint"),
            (#"{"kind":"captureState"}"#, "message.state"),
            (#"{"kind":"captureState","state":"armed"}"#, "message.state"),
            (#"{"kind":"captureState","state":{}}"#, "message.state.phase"),
            (#"{"kind":"captureState","state":{"phase":"armed"}}"#, "message.state.readiness"),
            (#"{"kind":"captureState","state":{"phase":"armed","readiness":true}}"#, "message.state.readiness"),
            (#"{"kind":"captureState","state":{"phase":"armed","readiness":{}}}"#, "message.state.readiness.isReady"),
            (#"{"kind":"captureState","state":{"phase":"armed","readiness":{"isReady":"yes","passedCheckCount":1,"totalCheckCount":2}}}"#,
             "message.state.readiness.isReady"),
            (#"{"kind":"captureState","state":{"phase":"armed","readiness":{"isReady":true,"totalCheckCount":2}}}"#,
             "message.state.readiness.passedCheckCount"),
            (#"{"kind":"captureState","state":{"phase":"armed","readiness":{"isReady":true,"passedCheckCount":1,"totalCheckCount":"2"}}}"#,
             "message.state.readiness.totalCheckCount"),
            (#"{"kind":"captureState","state":{"phase":"armed","readiness":{"isReady":true,"passedCheckCount":1,"totalCheckCount":2,"blockingCheckIDs":"level"}}}"#,
             "message.state.readiness.blockingCheckIDs"),
            (#"{"kind":"captureState","state":{"phase":"armed","readiness":{"isReady":true,"passedCheckCount":1,"totalCheckCount":2,"blockingCheckIDs":[1]}}}"#,
             "message.state.readiness.blockingCheckIDs"),
            (#"{"kind":"liveForm"}"#, "message.sample"),
            (#"{"kind":"liveForm","sample":[]}"#, "message.sample"),
            (#"{"kind":"liveForm","sample":{"cadenceStepsPerMinute":"172"}}"#, "message.sample.cadenceStepsPerMinute"),
            (#"{"kind":"liveForm","sample":{"groundContactTimeMilliseconds":true}}"#, "message.sample.groundContactTimeMilliseconds"),
            (#"{"kind":"liveForm","sample":{"verticalOscillationCentimeters":{}}}"#, "message.sample.verticalOscillationCentimeters"),
        ]
        for entry in cases {
            XCTAssertRefused(Outcomes.decoding(json: Fixtures.json(message: entry.message)), .malformed(path: entry.path), entry.message)
        }
    }

    func testAMalformedIdentifierOrTimeIsNamed() {
        let json = Fixtures.json()
        for bad in [#""not-a-uuid""#, #""""#, "17", "null", #""11111111-2222-3333-4444-55555555555""#] {
            let text = json.replacingOccurrences(of: #""\#(Fixtures.idText)""#, with: bad)
            XCTAssertRefused(Outcomes.decoding(json: text), .malformed(path: "id"), bad)
        }
        for bad in [#""700000000.5""#, "null", "true", "[]", #"{"seconds":1}"#] {
            let text = json.replacingOccurrences(of: "700000000.5", with: bad)
            XCTAssertRefused(Outcomes.decoding(json: text), .malformed(path: "sentAt"), bad)
        }
    }

    /// A number too large for a `Double` is refused; which field or parser notices first is not pinned.
    func testATimeThatIsNotFiniteIsRefused() {
        let text = Fixtures.json().replacingOccurrences(of: "700000000.5", with: "1e999")
        guard let error = Outcomes.failure(Outcomes.decoding(json: text)) else { return }
        guard case .malformed = error else {
            XCTFail("expected malformed, got \(error)")
            return
        }
    }
}
