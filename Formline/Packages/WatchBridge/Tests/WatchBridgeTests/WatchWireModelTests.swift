import Core
import Foundation
import WatchBridge
import XCTest

/// The wire form checked against a second description of it (`WireModel`) and a second reader and writer
/// (`WireTree`), over a seeded population of envelopes rather than a hand-picked few.
///
/// The package's own tests encode and decode with the package's own coding. Here what it writes is taken apart
/// by other code, and what it reads was put together by other code.
final class WatchWireModelTests: XCTestCase {
    private static let population = WireModel.population(count: 600, seed: 0x00F0_871E)
    private static var everything: [WatchEnvelope] { Fixtures.everyEnvelope + population }

    func testThePopulationIsRepeatableAndCoversEveryKindAndToken() {
        XCTAssertEqual(WireModel.population(count: 600, seed: 0x00F0_871E), Self.population, "the same seed gives the same envelopes")
        XCTAssertNotEqual(WireModel.population(count: 600, seed: 0x00F0_871F), Self.population)
        var commands = Set<WatchRemoteCommand>()
        var phases = Set<WatchCapturePhase>()
        var checkpoints = Set<WatchCheckpointKind>()
        var samples = 0
        for envelope in Self.population {
            switch envelope.message {
            case .remoteCommand(let command): commands.insert(command)
            case .captureState(let state): phases.insert(state.phase)
            case .checkpoint(let checkpoint): checkpoints.insert(checkpoint)
            case .liveForm: samples += 1
            }
        }
        XCTAssertEqual(commands.count, WatchRemoteCommand.allCases.count)
        XCTAssertEqual(phases.count, WatchCapturePhase.allCases.count)
        XCTAssertEqual(checkpoints.count, WatchCheckpointKind.allCases.count)
        XCTAssertGreaterThan(samples, 50)
    }

    // MARK: What the package writes, read by other code

    /// Wire form v1: `{"schemaVersion":1,"id":"<UUID>","sentAt":<seconds>,"message":{"kind":…}}` with exactly
    /// one payload key, no nulls, and a missing value having no key.
    func testTheBytesWrittenHoldExactlyWhatTheLayoutSays() throws {
        for envelope in Self.everything {
            let written = try WireTree.parse(envelope.encodedData())
            XCTAssertEqual(written, WireModel.tree(for: envelope), "\(envelope)")
        }
    }

    /// "Both are written by the same `encode(to:)` … so they hold exactly the same fields."
    func testTheDictionaryWrittenHoldsExactlyTheSameFieldsAsTheBytes() throws {
        for envelope in Self.everything {
            let dictionary = try envelope.encodedPropertyList()
            XCTAssertTrue(JSONSerialization.isValidJSONObject(dictionary))
            let written = try WireTree.parse(JSONSerialization.data(withJSONObject: dictionary))
            XCTAssertEqual(written, WireModel.tree(for: envelope), "\(envelope)")
        }
    }

    /// "The envelope as UTF-8 JSON with sorted keys": no white space, and every object's keys in order.
    func testTheBytesAreCompactWithSortedKeys() throws {
        for envelope in Self.everything {
            let text = String(decoding: try envelope.encodedData(), as: UTF8.self)
            let tree = try WireTree.parse(Data(text.utf8))
            for path in tree.objectPaths {
                guard case .object(let members)? = tree.value(at: path) else { return XCTFail("no object at \(path)") }
                var searchFrom = text.startIndex
                for key in members.keys.sorted() {
                    guard let found = text.range(of: "\"\(key)\":", range: searchFrom..<text.endIndex) else {
                        return XCTFail("\(key) is out of order in \(text)")
                    }
                    searchFrom = found.upperBound
                }
            }
            if case .captureState = envelope.message { continue }   // identifiers may hold spaces of their own
            XCTAssertNil(text.rangeOfCharacter(from: .whitespacesAndNewlines), text)
        }
    }

    // MARK: What other code writes, read by the package

    func testPayloadsWrittenByHandDecodeToTheSameEnvelopes() {
        for envelope in Self.everything {
            let tree = WireModel.tree(for: envelope)
            XCTAssertDecoded(Outcomes.decoding(data: tree.data), envelope)
            if let dictionary = tree.propertyList {
                XCTAssertDecoded(Outcomes.decoding(propertyList: dictionary), envelope)
            } else {
                XCTFail("the model of \(envelope) is not a property list")
            }
        }
    }

    /// Key order and white space are not part of the form.
    func testAnySpellingOfTheSameFieldsIsTheSameEnvelope() {
        var generator = SeededGenerator(seed: 0x5BE1_1146)
        for envelope in Self.population.prefix(200) {
            let tree = WireModel.tree(for: envelope)
            let spacing = [" ", "\n", "\t ", "\r\n  "].randomElement(using: &generator) ?? " "
            let text = tree.text(keyOrder: { $0.shuffled(using: &generator) }, spacing: spacing)
            XCTAssertDecoded(Outcomes.decoding(json: text), envelope, text)
        }
    }

    // MARK: Numbers

    /// A time and a reading "must arrive with every bit [they] left with", by every road an envelope can take:
    /// the bytes, the dictionary, and the dictionary after the link has serialized it.
    func testEveryNumberArrivesBitForBitByEveryRoad() throws {
        func bits(_ envelope: WatchEnvelope) -> [UInt64] {
            var values = [envelope.sentAt.timeIntervalSinceReferenceDate.bitPattern]
            if case .liveForm(let sample) = envelope.message {
                values += LiveFormSample.metrics.map { sample.value(for: $0)?.bitPattern ?? UInt64.max }
            }
            return values
        }
        for envelope in Self.population {
            let expected = bits(envelope)
            XCTAssertEqual(bits(try WatchEnvelope.decode(data: envelope.encodedData())), expected, "bytes")
            let dictionary = try envelope.encodedPropertyList()
            XCTAssertEqual(bits(try WatchEnvelope.decode(propertyList: dictionary)), expected, "dictionary")
            let carried = try PropertyListSerialization.data(fromPropertyList: dictionary, format: .binary, options: 0)
            let arrived = try XCTUnwrap(try PropertyListSerialization.propertyList(from: carried, options: [], format: nil) as? [String: Any])
            XCTAssertEqual(bits(try WatchEnvelope.decode(propertyList: arrived)), expected, "serialized dictionary")
        }
    }

    /// The dictionary road keeps the largest and smallest finite numbers too (the package's own test of the
    /// extremes goes through the bytes only).
    func testExtremeFiniteValuesSurviveTheDictionaryRoad() throws {
        let sample = LiveFormSample(cadenceStepsPerMinute: Double.greatestFiniteMagnitude,
                                    groundContactTimeMilliseconds: Double.leastNonzeroMagnitude,
                                    verticalOscillationCentimeters: Double.leastNormalMagnitude)
        for seconds in [1e300, -1e300, Double.leastNonzeroMagnitude, 0.1 + 0.2] {
            let envelope = WatchEnvelope(id: Fixtures.id, sentAt: Date(timeIntervalSinceReferenceDate: seconds), message: .liveForm(sample))
            XCTAssertDecoded(Outcomes.decoding(propertyList: try envelope.encodedPropertyList()), envelope, "\(seconds)")
        }
    }

    /// The types an Apple link hands over are Foundation objects, not Swift values.
    func testADictionaryOfFoundationObjectsDecodes() {
        let sample = NSMutableDictionary()
        sample["cadenceStepsPerMinute"] = NSNumber(value: 171.33333333333334)
        sample["groundContactTimeMilliseconds"] = NSNumber(value: 238)
        let message = NSMutableDictionary()
        message["kind"] = NSString(string: "liveForm")
        message["sample"] = sample
        let dictionary: [String: Any] = [
            "schemaVersion": NSNumber(value: 1), "id": NSString(string: Fixtures.idText),
            "sentAt": NSNumber(value: 700_000_000.5), "message": message,
        ]
        let expected = LiveFormSample(cadenceStepsPerMinute: 171.33333333333334, groundContactTimeMilliseconds: 238)
        XCTAssertDecoded(Outcomes.decoding(propertyList: dictionary),
                         WatchEnvelope(id: Fixtures.id, sentAt: Fixtures.sentAt, message: .liveForm(expected)))

        // A boolean object is not a version number, and a number object is not a boolean.
        var mistyped = dictionary
        mistyped["schemaVersion"] = NSNumber(value: true)
        XCTAssertRefused(Outcomes.decoding(propertyList: mistyped), .malformed(path: "schemaVersion"))
        let readiness: [String: Any] = ["isReady": NSNumber(value: 1), "passedCheckCount": 1, "totalCheckCount": 1]
        let state: [String: Any] = ["kind": "captureState", "state": ["phase": "armed", "readiness": readiness] as [String: Any]]
        XCTAssertRefused(Outcomes.decoding(propertyList: Fixtures.dictionary(message: state)),
                         .malformed(path: "message.state.readiness.isReady"))
    }

    // MARK: The reader does not depend on where the bytes sit

    func testASliceOfALargerBufferDecodes() throws {
        for envelope in Fixtures.everyEnvelope.prefix(12) {
            let payload = try envelope.encodedData()
            var buffer = Data("leading junk ".utf8)
            let start = buffer.count
            buffer.append(payload)
            buffer.append(Data(" trailing junk".utf8))
            let slice = buffer[start..<(start + payload.count)]
            XCTAssertNotEqual(slice.startIndex, 0)
            XCTAssertDecoded(Outcomes.decoding(data: slice), envelope)
        }
    }
}
