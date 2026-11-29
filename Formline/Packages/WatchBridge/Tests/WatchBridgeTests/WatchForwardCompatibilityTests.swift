import Core
import Foundation
import WatchBridge
import XCTest

/// The iPhone app and the Watch app are separate binaries and will not always be on the same build.
/// Two promises make that safe, and both are checked here for every message, in both forms:
///
/// 1. Within a schema version, "keys this build does not know are ignored": a newer build may add a field.
/// 2. "A version outside `supportedSchemaVersions` is refused with `unsupportedSchemaVersion` and nothing else
///    is examined": a new layout is never half-read.
final class WatchForwardCompatibilityTests: XCTestCase {
    private static let population = Fixtures.everyEnvelope + WireModel.population(count: 150, seed: 0xF0_4A4D)

    /// Values a newer build might put under a new key, of every JSON type, some nested and some reusing
    /// the names of keys that mean something elsewhere in the layout.
    private static let futureValues: [WireTree] = [
        .null, .bool(true), .bool(false), .number(0), .number(-3.5), .number(1e30), .string(""), .string("armed"),
        .list([]), .list([.number(1), .string("two"), .list([.bool(false)]), .object(["kind": .string("liveForm")])]),
        .object([:]),
        .object(["schemaVersion": .number(99), "kind": .string("somethingNew"), "id": .number(7),
                 "message": .object(["command": .string("pause")]), "sample": .list([.null])]),
    ]

    // MARK: 1. Unknown fields are tolerated

    func testAnUnknownKeyAnywhereChangesNothing() {
        for envelope in Self.population {
            let tree = WireModel.tree(for: envelope)
            for path in tree.objectPaths {
                for (index, value) in Self.futureValues.enumerated() {
                    let extended = tree.setting(value, at: path + ["addedInANewerBuild"])
                    let note = "\(value.typeName) #\(index) added at '\(WireModel.dotted(path))'"
                    XCTAssertDecoded(Outcomes.decoding(data: extended.data), envelope, note)
                    if let dictionary = extended.propertyList {
                        XCTAssertDecoded(Outcomes.decoding(propertyList: dictionary), envelope, note)
                    }
                }
            }
        }
    }

    /// Many new keys at once, at every level, including ones that sort before and after the known keys.
    func testManyUnknownKeysAtEveryLevelChangeNothing() {
        for envelope in Self.population {
            var tree = WireModel.tree(for: envelope)
            for path in tree.objectPaths {
                for (index, value) in Self.futureValues.enumerated() {
                    tree = tree.setting(value, at: path + ["\(index % 2 == 0 ? "A" : "zz")_future\(index)"])
                }
            }
            XCTAssertDecoded(Outcomes.decoding(data: tree.data), envelope)
        }
    }

    /// The payload keys of the other kinds are unknown keys to the kind that is stated.
    func testThePayloadOfAnotherKindIsAnUnknownKey() {
        let payloads: [String: WireTree] = [
            "command": .string("pause"), "checkpoint": .number(7), "state": .string("armed"), "sample": .list([]),
        ]
        for envelope in Fixtures.everyEnvelope {
            var tree = WireModel.tree(for: envelope)
            for (key, value) in payloads where tree.value(at: ["message", key]) == nil {
                tree = tree.setting(value, at: ["message", key])
            }
            XCTAssertDecoded(Outcomes.decoding(data: tree.data), envelope)
        }
    }

    /// What is NOT tolerated within a version: a token this build does not know. An older build must not act
    /// on a command, phase or checkpoint it does not understand, and says which one it was.
    func testAnUnknownTokenIsRefusedByNameAndTheNextMessageStillDecodes() {
        for envelope in Fixtures.everyEnvelope {
            let tree = WireModel.tree(for: envelope)
            for node in tree.nodes where WireModel.isToken(node.path) {
                let changed = tree.setting(.string("addedInANewerBuild"), at: node.path)
                let expected: WatchCodingError = node.path == ["message", "kind"]
                    ? .unknownMessageKind("addedInANewerBuild")
                    : .unknownValue(field: WireModel.dotted(node.path), value: "addedInANewerBuild")
                XCTAssertRefused(Outcomes.decoding(data: changed.data), expected)
                if let dictionary = changed.propertyList {
                    XCTAssertRefused(Outcomes.decoding(propertyList: dictionary), expected)
                }
                // Refusing one message leaves nothing behind: the reader has no state.
                XCTAssertDecoded(Outcomes.decoding(data: tree.data), envelope)
            }
        }
    }

    // MARK: 2. Unknown versions are refused cleanly

    private static let otherVersions = [2, 3, 0, -1, 17, 1_000_000, Int(Int32.max)]

    func testAnyOtherVersionIsRefusedForItsVersionWhateverElseThePayloadHolds() {
        var generator = SeededGenerator(seed: 0x2B0B)
        // `nil` removes the key.
        let replacements: [WireTree?] = [nil, .null, .number(7), .string("new"), .list([]), .object([:])]
        for envelope in Self.population {
            let version = Self.otherVersions.randomElement(using: &generator) ?? 2
            var tree = WireModel.tree(for: envelope).setting(.number(Double(version)), at: ["schemaVersion"])
            // A newer layout may have dropped, retyped or renamed anything else.
            for node in tree.nodes where node.path != ["schemaVersion"] {
                guard Bool.random(using: &generator) else { continue }
                let replacement: WireTree? = replacements[Int.random(in: 0..<replacements.count, using: &generator)]
                tree = tree.setting(replacement, at: node.path)
            }
            tree = tree.setting(.object(["layout": .string("unknown")]), at: ["addedInVersion\(version)"])
            XCTAssertRefused(Outcomes.decoding(data: tree.data), .unsupportedSchemaVersion(version), tree.text())
            if let dictionary = tree.propertyList {
                XCTAssertRefused(Outcomes.decoding(propertyList: dictionary), .unsupportedSchemaVersion(version), tree.text())
            }
        }
    }

    /// A newer layout may also use what version 1 never does: a real date, raw bytes. In the dictionary form
    /// those are ordinary property-list values, and the answer must still be the version, so the receiver can
    /// tell "the other app is newer" from "this payload is broken".
    func testADictionaryInANewerLayoutIsRefusedForItsVersionEvenWithValuesVersionOneNeverUses() {
        let newValues: [(String, Any)] = [
            ("a date", Date(timeIntervalSinceReferenceDate: 700_000_000)),
            ("raw bytes", Data([1, 2, 3])),
            ("a number that is not finite", Double.infinity),
        ]
        for version in Self.otherVersions {
            for (name, value) in newValues {
                var dictionary = Fixtures.dictionary()
                dictionary["schemaVersion"] = version
                dictionary["sentAt"] = value
                XCTAssertRefused(Outcomes.decoding(propertyList: dictionary), .unsupportedSchemaVersion(version), "\(name) as sentAt")
                dictionary = Fixtures.dictionary(message: ["kind": "batch", "samples": value])
                dictionary["schemaVersion"] = version
                XCTAssertRefused(Outcomes.decoding(propertyList: dictionary), .unsupportedSchemaVersion(version), "\(name) inside the message")
                XCTAssertRefused(Outcomes.decoding(propertyList: ["schemaVersion": version, "blob": value]),
                                 .unsupportedSchemaVersion(version), "\(name) and nothing else")
            }
        }
        // In version 1 itself such a value is still refused as not being the wire form.
        var dictionary = Fixtures.dictionary()
        dictionary["sentAt"] = Date(timeIntervalSinceReferenceDate: 700_000_000)
        XCTAssertRefused(Outcomes.decoding(propertyList: dictionary), .invalidPropertyList)
        // And a version that is not a whole number is not a version: the dictionary is judged as a whole.
        dictionary["schemaVersion"] = "2"
        XCTAssertRefused(Outcomes.decoding(propertyList: dictionary), .invalidPropertyList)
        dictionary["sentAt"] = 700_000_000.5
        XCTAssertRefused(Outcomes.decoding(propertyList: dictionary), .malformed(path: "schemaVersion"))
    }

    /// The version is judged before the size of a dictionary too.
    func testAnOversizedDictionaryInANewerLayoutIsRefusedForItsVersion() {
        var dictionary = Fixtures.dictionary()
        dictionary["schemaVersion"] = 2
        dictionary["padding"] = String(repeating: "x", count: WatchEnvelope.maximumEncodedBytes)
        XCTAssertRefused(Outcomes.decoding(propertyList: dictionary), .unsupportedSchemaVersion(2))
    }

    /// The build writes the one version it reads, and the two constants cannot drift apart unnoticed.
    func testThisBuildWritesAVersionItReadsAndEveryEnvelopeCarriesIt() throws {
        XCTAssertTrue(WatchEnvelope.supportedSchemaVersions.contains(WatchEnvelope.currentSchemaVersion))
        XCTAssertEqual(WatchEnvelope.supportedSchemaVersions.upperBound, WatchEnvelope.currentSchemaVersion,
                       "a build never claims to read a layout newer than the one it writes")
        for envelope in Self.population {
            XCTAssertEqual(envelope.schemaVersion, WatchEnvelope.currentSchemaVersion)
            XCTAssertEqual(try WatchEnvelope.decode(data: envelope.encodedData()).schemaVersion, WatchEnvelope.currentSchemaVersion)
        }
    }
}
