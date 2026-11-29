import Core
import Foundation
import WatchBridge
import XCTest

/// Round trips for every message, through every form an envelope travels in.
final class WatchMessageRoundTripTests: XCTestCase {
    // MARK: The fixture really is every message

    func testTheFixtureCoversEveryKindCommandPhaseCheckpointAndValueCombination() {
        let messages = Fixtures.everyMessage
        XCTAssertEqual(Set(messages.map(\.kind)), Set(WatchMessage.Kind.allCases))

        var commands = Set<WatchRemoteCommand>()
        var phases = Set<WatchCapturePhase>()
        var checkpoints = Set<WatchCheckpointKind>()
        var valuePatterns = Set<[Bool]>()
        for message in messages {
            switch message {
            case .remoteCommand(let command): commands.insert(command)
            case .captureState(let state): phases.insert(state.phase)
            case .checkpoint(let checkpoint): checkpoints.insert(checkpoint)
            case .liveForm(let sample):
                valuePatterns.insert(LiveFormSample.metrics.map { sample.value(for: $0) != nil })
            }
        }
        XCTAssertEqual(commands, Set(WatchRemoteCommand.allCases))
        XCTAssertEqual(commands, [.arm, .start, .stop, .cancel], "remoteCommand(.arm/.start/.stop/.cancel)")
        XCTAssertEqual(phases, Set(WatchCapturePhase.allCases))
        XCTAssertEqual(checkpoints, Set(WatchCheckpointKind.allCases))
        XCTAssertEqual(valuePatterns.count, 8, "cadence, ground contact time and vertical oscillation, each optional")
        XCTAssertEqual(Set(messages).count, messages.count, "no message is listed twice")
        XCTAssertEqual(Fixtures.everyEnvelope.count, messages.count)
        XCTAssertEqual(Set(Fixtures.everyEnvelope.map(\.id)).count, messages.count)
    }

    // MARK: Data

    func testEveryMessageSurvivesTheTripThroughData() {
        for envelope in Fixtures.everyEnvelope {
            guard case .success(let data) = Outcomes.encodingData(envelope) else {
                XCTFail("could not encode \(envelope)")
                continue
            }
            XCTAssertDecoded(Outcomes.decoding(data: data), envelope)
            XCTAssertLessThan(data.count, 2048, "a real envelope is small")
        }
    }

    func testEqualEnvelopesGiveIdenticalBytes() throws {
        for envelope in Fixtures.everyEnvelope {
            let copy = WatchEnvelope(id: envelope.id, sentAt: envelope.sentAt, message: envelope.message)
            XCTAssertEqual(try envelope.encodedData(), try copy.encodedData())
            XCTAssertEqual(try envelope.encodedData(), try envelope.encodedData())
        }
    }

    func testDecodingThenEncodingGivesTheSameBytesBack() throws {
        for envelope in Fixtures.everyEnvelope {
            let data = try envelope.encodedData()
            XCTAssertEqual(try WatchEnvelope.decode(data: data).encodedData(), data)
        }
    }

    // MARK: Property-list dictionary

    func testEveryMessageSurvivesTheTripThroughAPropertyListDictionary() throws {
        for envelope in Fixtures.everyEnvelope {
            let dictionary = try envelope.encodedPropertyList()
            XCTAssertDecoded(Outcomes.decoding(propertyList: dictionary), envelope)
        }
    }

    func testTheDictionaryHoldsTheFourFieldsAndOnlyPropertyListValues() throws {
        for envelope in Fixtures.everyEnvelope {
            let dictionary = try envelope.encodedPropertyList()
            XCTAssertEqual(Set(dictionary.keys), ["schemaVersion", "id", "sentAt", "message"])
            XCTAssertEqual(dictionary["schemaVersion"] as? Int, 1)
            XCTAssertEqual(dictionary["id"] as? String, envelope.id.uuidString)
            XCTAssertEqual(dictionary["sentAt"] as? Double, envelope.sentAt.timeIntervalSinceReferenceDate)
            XCTAssertEqual((dictionary["message"] as? [String: Any])?["kind"] as? String, envelope.message.kind.rawValue)
            XCTAssertTrue(PropertyListSerialization.propertyList(dictionary, isValidFor: .binary), "\(envelope.message)")
            XCTAssertTrue(PropertyListSerialization.propertyList(dictionary, isValidFor: .xml), "\(envelope.message)")
            XCTAssertTrue(JSONSerialization.isValidJSONObject(dictionary))
        }
    }

    /// The Watch link serializes the dictionary itself on the way across. Both property-list formats are
    /// tried, because they keep numbers differently (binary keeps the bits, XML writes text).
    func testEveryMessageSurvivesTheDictionaryBeingSerializedAsAPropertyList() throws {
        for format in [PropertyListSerialization.PropertyListFormat.binary, .xml] {
            for envelope in Fixtures.everyEnvelope {
                let sent = try envelope.encodedPropertyList()
                let bytes = try PropertyListSerialization.data(fromPropertyList: sent, format: format, options: 0)
                let arrived = try PropertyListSerialization.propertyList(from: bytes, options: [], format: nil)
                let dictionary = try XCTUnwrap(arrived as? [String: Any])
                XCTAssertDecoded(Outcomes.decoding(propertyList: dictionary), envelope, "\(format)")
            }
        }
    }

    func testADictionaryBuiltByHandFromSwiftValuesDecodes() {
        let dictionary: [String: Any] = [
            "schemaVersion": 1,
            "id": Fixtures.idText,
            "sentAt": 700_000_000.5,
            "message": [
                "kind": "captureState",
                "state": [
                    "phase": "armed",
                    "readiness": ["isReady": false, "passedCheckCount": 4, "totalCheckCount": 6, "blockingCheckIDs": ["level", "distance"]],
                ] as [String: Any],
            ] as [String: Any],
        ]
        let expected = WatchEnvelope(id: Fixtures.id, sentAt: Fixtures.sentAt,
                                     message: .captureState(WatchCaptureState(phase: .armed, readiness: Fixtures.readinessSamples[3])))
        XCTAssertDecoded(Outcomes.decoding(propertyList: dictionary), expected)
    }

    /// Whole numbers may arrive as integers where the layout has a decimal number (a property list keeps the
    /// two apart, and a sender's `172.0` can come back as `172`). They are the same value.
    func testIntegersAreAcceptedWhereDecimalNumbersAreExpected() {
        let dictionary: [String: Any] = [
            "schemaVersion": 1,
            "id": Fixtures.idText,
            "sentAt": 700_000_000,
            "message": ["kind": "liveForm", "sample": ["cadenceStepsPerMinute": 172, "groundContactTimeMilliseconds": 238]] as [String: Any],
        ]
        let expected = WatchEnvelope(id: Fixtures.id, sentAt: Date(timeIntervalSinceReferenceDate: 700_000_000),
                                     message: .liveForm(LiveFormSample(cadenceStepsPerMinute: 172, groundContactTimeMilliseconds: 238)))
        XCTAssertDecoded(Outcomes.decoding(propertyList: dictionary), expected)
    }

    // MARK: Codable with stock coders

    func testEveryEnvelopeSurvivesStockJSONAndPropertyListCoders() throws {
        for envelope in Fixtures.everyEnvelope {
            let json = try JSONEncoder().encode(envelope)
            XCTAssertEqual(try JSONDecoder().decode(WatchEnvelope.self, from: json), envelope)
            let propertyList = try PropertyListEncoder().encode(envelope)
            XCTAssertEqual(try PropertyListDecoder().decode(WatchEnvelope.self, from: propertyList), envelope)
        }
    }

    func testEveryBareMessageIsCodableOnItsOwn() throws {
        for message in Fixtures.everyMessage {
            let json = try JSONEncoder().encode(message)
            XCTAssertEqual(try JSONDecoder().decode(WatchMessage.self, from: json), message)
            let propertyList = try PropertyListEncoder().encode(message)
            XCTAssertEqual(try PropertyListDecoder().decode(WatchMessage.self, from: propertyList), message)
        }
    }

    /// "The time is written as a plain number, so the encoder's date setting has no say."
    func testTheEncodersDateSettingDoesNotChangeTheBytes() throws {
        let plain = JSONEncoder()
        plain.outputFormatting = [.sortedKeys]
        let iso = JSONEncoder()
        iso.outputFormatting = [.sortedKeys]
        iso.dateEncodingStrategy = .iso8601
        let milliseconds = JSONEncoder()
        milliseconds.outputFormatting = [.sortedKeys]
        milliseconds.dateEncodingStrategy = .millisecondsSince1970
        for envelope in Fixtures.everyEnvelope {
            let expected = try envelope.encodedData()
            XCTAssertEqual(try plain.encode(envelope), expected)
            XCTAssertEqual(try iso.encode(envelope), expected)
            XCTAssertEqual(try milliseconds.encode(envelope), expected)
        }
    }

    // MARK: Fields of the envelope

    /// `sentAt` travels as seconds since the reference date, the number a `Date` stores, so no bit is lost.
    func testSentAtSurvivesBitForBitThroughBothForms() throws {
        let seconds: [Double] = [
            0, 1, -1, 0.1, 700_000_000.5, 785_426_531.123_456_7, 815_000_000.000_000_1, -978_307_200,
            1.0 / 3.0, 4_102_444_800.999_999, 123_456.789_012_345_6, 0.000_001,
        ]
        for value in seconds {
            let envelope = WatchEnvelope(id: Fixtures.id, sentAt: Date(timeIntervalSinceReferenceDate: value), message: .remoteCommand(.stop))
            let fromData = try WatchEnvelope.decode(data: envelope.encodedData())
            XCTAssertEqual(fromData.sentAt.timeIntervalSinceReferenceDate.bitPattern, value.bitPattern, "\(value) through data")
            let fromDictionary = try WatchEnvelope.decode(propertyList: envelope.encodedPropertyList())
            XCTAssertEqual(fromDictionary.sentAt.timeIntervalSinceReferenceDate.bitPattern, value.bitPattern, "\(value) through a dictionary")
        }
    }

    /// The pure-Swift JSON path keeps even the largest and smallest finite numbers.
    func testExtremeFiniteValuesSurviveTheTripThroughData() throws {
        let sample = LiveFormSample(cadenceStepsPerMinute: Double.greatestFiniteMagnitude,
                                    groundContactTimeMilliseconds: Double.leastNonzeroMagnitude,
                                    verticalOscillationCentimeters: Double.leastNormalMagnitude)
        let envelope = WatchEnvelope(id: Fixtures.id, sentAt: Date(timeIntervalSinceReferenceDate: 1e300), message: .liveForm(sample))
        XCTAssertEqual(try WatchEnvelope.decode(data: envelope.encodedData()), envelope)
    }

    func testIdentifiersSurviveAndLowerCaseIsAccepted() throws {
        for number in [0, 1, 255, 256, 65_535] {
            let envelope = Fixtures.envelope(.checkpoint(.armed), number: number)
            XCTAssertEqual(try WatchEnvelope.decode(data: envelope.encodedData()).id, Fixtures.uuid(number))
        }
        let lowerCase = Fixtures.json().replacingOccurrences(of: Fixtures.idText, with: "abcdef01-2222-3333-4444-555555555555")
        let decoded = try WatchEnvelope.decode(data: Data(lowerCase.utf8))
        XCTAssertEqual(decoded.id.uuidString, "ABCDEF01-2222-3333-4444-555555555555")
    }

    // MARK: Making envelopes

    func testANewEnvelopeIsInTheCurrentLayout() {
        let envelope = WatchEnvelope(id: Fixtures.id, sentAt: Fixtures.sentAt, message: .remoteCommand(.arm))
        XCTAssertEqual(envelope.schemaVersion, 1)
        XCTAssertEqual(WatchEnvelope.currentSchemaVersion, 1)
        XCTAssertEqual(WatchEnvelope.supportedSchemaVersions, 1...1)
        XCTAssertTrue(WatchEnvelope.supportedSchemaVersions.contains(WatchEnvelope.currentSchemaVersion))
        XCTAssertEqual(envelope.id, Fixtures.id)
        XCTAssertEqual(envelope.sentAt, Fixtures.sentAt)
        XCTAssertEqual(envelope.message, .remoteCommand(.arm))
    }

    func testAnEnvelopeCanBeStampedByAnInjectedClock() {
        let clock = ManualDateProvider(Fixtures.sentAt)
        let first = WatchEnvelope(id: Fixtures.uuid(1), message: .checkpoint(.armed), clock: clock)
        clock.advance(by: 2.5)
        let second = WatchEnvelope(id: Fixtures.uuid(2), message: .checkpoint(.recordingStarted), clock: clock)
        XCTAssertEqual(first.sentAt, Fixtures.sentAt)
        XCTAssertEqual(second.sentAt, Fixtures.sentAt.addingTimeInterval(2.5))
        XCTAssertEqual(first.age(at: second.sentAt), 2.5, accuracy: 1e-9)
        XCTAssertEqual(second.age(at: first.sentAt), -2.5, accuracy: 1e-9, "negative when the sender's clock is ahead")
    }

    func testEnvelopesMadeWithoutAnIdentifierGetDifferentOnes() {
        let first = WatchEnvelope(sentAt: Fixtures.sentAt, message: .remoteCommand(.arm))
        let second = WatchEnvelope(sentAt: Fixtures.sentAt, message: .remoteCommand(.arm))
        XCTAssertNotEqual(first.id, second.id)
        XCTAssertNotEqual(first, second)
    }
}
