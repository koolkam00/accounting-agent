import Core
import Foundation
import WatchBridge
import XCTest

/// "… never a crash." Bytes and dictionaries that are not an envelope at all, damaged envelopes, and the
/// edges of what is tolerated and what cannot be written.
final class WatchEnvelopeDamageTests: XCTestCase {
    // MARK: Not an envelope at all

    func testThingsThatAreNotJSONObjectsAreMalformedAtTheTop() {
        for text in ["", " ", "{", "}", "[]", "[{}]", "null", "true", "7", #""text""#, "not json", "<plist></plist>", "\u{0}"] {
            XCTAssertRefused(Outcomes.decoding(json: text), .malformed(path: ""), text)
        }
        XCTAssertRefused(Outcomes.decoding(data: Data()), .malformed(path: ""))
        XCTAssertRefused(Outcomes.decoding(data: Data([0xFF, 0xFE, 0x00, 0x01])), .malformed(path: ""))
        XCTAssertRefused(Outcomes.decoding(json: Fixtures.json() + "trailing"), .malformed(path: ""))
        XCTAssertRefused(Outcomes.decoding(propertyList: [:]), .malformed(path: "schemaVersion"))
    }

    func testABinaryPropertyListIsNotMistakenForAnEnvelope() throws {
        let envelope = Fixtures.envelope(.remoteCommand(.start))
        let binary = try PropertyListSerialization.data(fromPropertyList: envelope.encodedPropertyList(), format: .binary, options: 0)
        XCTAssertRefused(Outcomes.decoding(data: binary), .malformed(path: ""))
    }

    /// Every way of cutting a real payload short is refused cleanly.
    func testEveryTruncationOfEveryMessageIsRefused() throws {
        for envelope in Fixtures.everyEnvelope {
            let data = try envelope.encodedData()
            for length in 0..<data.count {
                XCTAssertRefused(Outcomes.decoding(data: data.prefix(length)), .malformed(path: ""), "first \(length) bytes of \(data.count)")
            }
        }
    }

    /// Never a crash: random bytes, and real payloads with bytes changed, either decode or are refused.
    func testRandomAndDamagedBytesNeverCrash() throws {
        var generator = SeededGenerator(seed: 0x57A7C4)
        var refused = 0
        for _ in 0..<400 {
            let length = Int.random(in: 0...300, using: &generator)
            let bytes = (0..<length).map { _ in UInt8.random(in: 0...255, using: &generator) }
            if case .failure = Outcomes.decoding(data: Data(bytes)) { refused += 1 }
        }
        XCTAssertEqual(refused, 400, "random bytes are never an envelope")

        var decoded = 0
        var damagedAndRefused = 0
        for envelope in Fixtures.everyEnvelope {
            let original = [UInt8](try envelope.encodedData())
            for _ in 0..<40 {
                var bytes = original
                let changes = Int.random(in: 1...3, using: &generator)
                for _ in 0..<changes {
                    bytes[Int.random(in: 0..<bytes.count, using: &generator)] = UInt8.random(in: 0...255, using: &generator)
                }
                switch Outcomes.decoding(data: Data(bytes)) {
                case .success: decoded += 1
                case .failure: damagedAndRefused += 1
                }
            }
        }
        XCTAssertEqual(decoded + damagedAndRefused, Fixtures.everyEnvelope.count * 40)
        XCTAssertGreaterThan(damagedAndRefused, 0)
    }

    func testAPayloadOverTheSizeLimitIsRefusedWithoutBeingParsed() {
        XCTAssertEqual(WatchEnvelope.maximumEncodedBytes, 65_536)
        let tooLarge = Data(repeating: UInt8(ascii: " "), count: WatchEnvelope.maximumEncodedBytes + 1)
        XCTAssertRefused(Outcomes.decoding(data: tooLarge), .payloadTooLarge(65_537))

        // At the limit the bytes are read: padding a real envelope with white space up to the limit still decodes.
        let envelope = Fixtures.envelope(.remoteCommand(.start))
        guard case .success(var padded) = Outcomes.encodingData(envelope) else { return XCTFail("could not encode") }
        padded.append(Data(repeating: UInt8(ascii: " "), count: WatchEnvelope.maximumEncodedBytes - padded.count))
        XCTAssertEqual(padded.count, WatchEnvelope.maximumEncodedBytes)
        XCTAssertDecoded(Outcomes.decoding(data: padded), envelope)

        var dictionary = Fixtures.dictionary()
        dictionary["padding"] = String(repeating: "x", count: WatchEnvelope.maximumEncodedBytes)
        guard let error = Outcomes.failure(Outcomes.decoding(propertyList: dictionary)) else { return }
        guard case .payloadTooLarge(let bytes) = error else { return XCTFail("expected payloadTooLarge, got \(error)") }
        XCTAssertGreaterThan(bytes, WatchEnvelope.maximumEncodedBytes)
    }

    // MARK: Dictionaries that are not the wire form

    func testADictionaryHoldingValuesTheWireFormNeverUsesIsRefused() {
        final class NotAPropertyListValue {}
        let unusable: [(String, Any)] = [
            ("a date", Date(timeIntervalSinceReferenceDate: 700_000_000)),
            ("raw bytes", Data([1, 2, 3])),
            ("not a number", Double.nan),
            ("infinity", Double.infinity),
            ("an identifier object", Fixtures.id),
            ("an arbitrary object", NotAPropertyListValue()),
        ]
        for (name, value) in unusable {
            for key in ["sentAt", "id", "message", "extra"] {
                var dictionary = Fixtures.dictionary()
                dictionary[key] = value
                XCTAssertRefused(Outcomes.decoding(propertyList: dictionary), .invalidPropertyList, "\(name) under \(key)")
            }
            XCTAssertRefused(Outcomes.decoding(propertyList: Fixtures.dictionary(message: ["kind": "remoteCommand", "command": value])),
                             .invalidPropertyList, "\(name) inside the message")
        }
    }

    func testAMistypedFieldInADictionaryIsNamed() {
        var dictionary = Fixtures.dictionary()
        dictionary["sentAt"] = "700000000.5"
        XCTAssertRefused(Outcomes.decoding(propertyList: dictionary), .malformed(path: "sentAt"))
        dictionary = Fixtures.dictionary()
        dictionary["id"] = 17
        XCTAssertRefused(Outcomes.decoding(propertyList: dictionary), .malformed(path: "id"))
        dictionary = Fixtures.dictionary()
        dictionary["message"] = "start"
        XCTAssertRefused(Outcomes.decoding(propertyList: dictionary), .malformed(path: "message"))
        XCTAssertRefused(Outcomes.decoding(propertyList: Fixtures.dictionary(message: ["kind": "remoteCommand"])), .malformed(path: "message.command"))
        XCTAssertRefused(Outcomes.decoding(propertyList: Fixtures.dictionary(message: ["kind": "liveForm", "sample": ["cadenceStepsPerMinute": "fast"]])),
                         .malformed(path: "message.sample.cadenceStepsPerMinute"))
    }

    /// A property list, unlike JSON, can hold a number that is not finite. Read with the stock property-list
    /// decoder, such a time is refused and such a reading is dropped, the same as everywhere else.
    func testNumbersThatAreNotFiniteInAPropertyListAreRefusedOrDropped() throws {
        func decoded(_ dictionary: [String: Any]) throws -> Result<WatchEnvelope, WatchCodingError> {
            let bytes = try PropertyListSerialization.data(fromPropertyList: dictionary, format: .binary, options: 0)
            do {
                return .success(try PropertyListDecoder().decode(WatchEnvelope.self, from: bytes))
            } catch let error as WatchCodingError {
                return .failure(error)
            }
        }
        for seconds in [Double.nan, .infinity, -.infinity] {
            var dictionary = Fixtures.dictionary()
            dictionary["sentAt"] = seconds
            XCTAssertRefused(try decoded(dictionary), .malformed(path: "sentAt"), "\(seconds)")
        }
        let sample: [String: Any] = ["cadenceStepsPerMinute": Double.nan, "groundContactTimeMilliseconds": 240.0,
                                     "verticalOscillationCentimeters": Double.infinity]
        XCTAssertDecoded(try decoded(Fixtures.dictionary(message: ["kind": "liveForm", "sample": sample])),
                         WatchEnvelope(id: Fixtures.id, sentAt: Fixtures.sentAt, message: .liveForm(LiveFormSample(groundContactTimeMilliseconds: 240))))
    }

    // MARK: What is tolerated

    /// Within one schema version a newer build may add a field. An older build ignores what it does not know.
    func testKeysThisBuildDoesNotKnowAreIgnored() {
        let message = #"{"kind":"remoteCommand","command":"start","pressedWithCrown":true}"#
        let text = Fixtures.json(message: message).replacingOccurrences(of: #""schemaVersion":1"#, with: #""schemaVersion":1,"hops":2"#)
        XCTAssertDecoded(Outcomes.decoding(json: text), WatchEnvelope(id: Fixtures.id, sentAt: Fixtures.sentAt, message: .remoteCommand(.start)))

        var dictionary = Fixtures.dictionary(message: ["kind": "checkpoint", "checkpoint": "armed", "strength": 2])
        dictionary["hops"] = 2
        XCTAssertDecoded(Outcomes.decoding(propertyList: dictionary), WatchEnvelope(id: Fixtures.id, sentAt: Fixtures.sentAt, message: .checkpoint(.armed)))
    }

    /// A payload key that belongs to another kind is ignored; the kind decides what is read.
    func testOnlyThePayloadOfTheStatedKindIsRead() {
        let message = #"{"kind":"checkpoint","checkpoint":"armed","command":"start","sample":{"cadenceStepsPerMinute":"x"}}"#
        XCTAssertDecoded(Outcomes.decoding(json: Fixtures.json(message: message)),
                         WatchEnvelope(id: Fixtures.id, sentAt: Fixtures.sentAt, message: .checkpoint(.armed)))
    }

    // MARK: Encoding

    func testAnEnvelopeWhoseTimeIsNotFiniteCannotBeWritten() {
        for seconds in [Double.nan, .infinity, -.infinity] {
            let envelope = WatchEnvelope(id: Fixtures.id, sentAt: Date(timeIntervalSinceReferenceDate: seconds), message: .remoteCommand(.start))
            guard case .failure(let error) = Outcomes.encodingData(envelope) else {
                XCTFail("encoded an envelope sent at \(seconds)")
                continue
            }
            XCTAssertEqual(error, .encodingFailed)
            do throws(WatchCodingError) {
                _ = try envelope.encodedPropertyList()
                XCTFail("made a dictionary for an envelope sent at \(seconds)")
            } catch {
                XCTAssertEqual(error, .encodingFailed)
            }
        }
    }
}
