import Core
import Foundation
import WatchBridge
import XCTest

/// Every field of every message, damaged one at a time: removed, or given a value of another type.
///
/// The package's own refusal tests list the damaged payloads by hand. Here they are produced by walking each
/// payload's tree, so no field of any message is left out, and the expected answer follows from two rules:
/// "a missing or mistyped field is `malformed(path:)`" with its dotted path, and "a missing value has no key"
/// for the few optional ones.
final class WatchStructuralDamageTests: XCTestCase {
    private static let population = Fixtures.everyEnvelope + WireModel.population(count: 120, seed: 0xDA_3A6E)

    func testRemovingAnyRequiredFieldNamesItAndRemovingAnOptionalOneLeavesItsValueOut() {
        var required = 0
        var optional = 0
        for envelope in Self.population {
            let tree = WireModel.tree(for: envelope)
            for node in tree.nodes {
                let damaged = tree.setting(nil, at: node.path)
                let note = "'\(WireModel.dotted(node.path))' removed from \(tree.text())"
                if WireModel.isOptional(node.path) {
                    optional += 1
                    let expected = WireModel.envelope(envelope, withoutOptionalAt: node.path)
                    XCTAssertDecoded(Outcomes.decoding(data: damaged.data), expected, note)
                    if let dictionary = damaged.propertyList { XCTAssertDecoded(Outcomes.decoding(propertyList: dictionary), expected, note) }
                } else {
                    required += 1
                    let expected = WatchCodingError.malformed(path: WireModel.dotted(node.path))
                    XCTAssertRefused(Outcomes.decoding(data: damaged.data), expected, note)
                    if let dictionary = damaged.propertyList { XCTAssertRefused(Outcomes.decoding(propertyList: dictionary), expected, note) }
                }
            }
        }
        XCTAssertGreaterThan(required, 1000, "the walk found the required fields")
        XCTAssertGreaterThan(optional, 100, "the walk found the optional fields")
    }

    /// A null stands for "no value": refused where a value is required, read as missing where it is optional.
    /// (Only the bytes can hold a null; a property list cannot.)
    func testANullIsAMissingValue() {
        for envelope in Self.population {
            let tree = WireModel.tree(for: envelope)
            for node in tree.nodes {
                let damaged = tree.setting(.null, at: node.path)
                if WireModel.isOptional(node.path) {
                    XCTAssertDecoded(Outcomes.decoding(data: damaged.data), WireModel.envelope(envelope, withoutOptionalAt: node.path))
                } else {
                    XCTAssertRefused(Outcomes.decoding(data: damaged.data), .malformed(path: WireModel.dotted(node.path)), damaged.text())
                }
            }
        }
    }

    func testAValueOfAnotherTypeIsRefusedAndNamesItsField() {
        let standIns: [WireTree] = [.bool(true), .number(7.25), .string("7"), .list([.string("x")]), .object(["x": .number(1)])]
        var checked = 0
        for envelope in Self.population {
            let tree = WireModel.tree(for: envelope)
            for node in tree.nodes {
                for replacement in standIns where replacement.typeName != node.value.typeName {
                    // A whole number is not expected at this point, so 7.25 is a wrong value for a count as well.
                    let damaged = tree.setting(replacement, at: node.path)
                    let expected = WatchCodingError.malformed(path: WireModel.dotted(node.path))
                    let note = "\(replacement.typeName) at '\(WireModel.dotted(node.path))' in \(damaged.text())"
                    XCTAssertRefused(Outcomes.decoding(data: damaged.data), expected, note)
                    if let dictionary = damaged.propertyList { XCTAssertRefused(Outcomes.decoding(propertyList: dictionary), expected, note) }
                    checked += 1
                }
            }
        }
        XCTAssertGreaterThan(checked, 3000, "the walk found the fields")
    }

    /// The fields that hold whole numbers refuse a number with a fraction rather than rounding it.
    func testAFractionWhereAWholeNumberBelongsIsRefused() {
        for envelope in Self.population {
            let tree = WireModel.tree(for: envelope)
            for path in [["schemaVersion"], ["message", "state", "readiness", "passedCheckCount"], ["message", "state", "readiness", "totalCheckCount"]]
            where tree.value(at: path) != nil {
                let damaged = tree.setting(.number(1.5), at: path)
                XCTAssertRefused(Outcomes.decoding(data: damaged.data), .malformed(path: WireModel.dotted(path)))
                if let dictionary = damaged.propertyList {
                    XCTAssertRefused(Outcomes.decoding(propertyList: dictionary), .malformed(path: WireModel.dotted(path)))
                }
            }
        }
    }

    /// One wrong element spoils the list of blocking checks; the error names the list.
    func testAWrongElementInTheListOfBlockingChecksNamesTheList() {
        let path = ["message", "state", "readiness", "blockingCheckIDs"]
        var checked = 0
        for envelope in Self.population {
            let tree = WireModel.tree(for: envelope)
            guard case .list(let elements)? = tree.value(at: path), !elements.isEmpty else { continue }
            for index in elements.indices {
                for wrong in [WireTree.number(3), .bool(false), .list([]), .object([:]), .null] {
                    var changed = elements
                    changed[index] = wrong
                    let damaged = tree.setting(.list(changed), at: path)
                    XCTAssertRefused(Outcomes.decoding(data: damaged.data), .malformed(path: WireModel.dotted(path)), damaged.text())
                    checked += 1
                }
            }
        }
        XCTAssertGreaterThan(checked, 100)
    }

    /// An identifier that is a string but not a UUID, and a time that is a number but not a time.
    func testAStringThatIsNotAnIdentifierIsRefused() {
        let tree = WireModel.tree(for: Fixtures.envelope(.remoteCommand(.start)))
        for text in ["", "x", "11111111-2222-3333-4444-55555555555", "1111111122223333444455555555555",
                     "g1111111-2222-3333-4444-555555555555", "armed"] {
            let damaged = tree.setting(.string(text), at: ["id"])
            XCTAssertRefused(Outcomes.decoding(data: damaged.data), .malformed(path: "id"), text)
            if let dictionary = damaged.propertyList {
                XCTAssertRefused(Outcomes.decoding(propertyList: dictionary), .malformed(path: "id"), text)
            }
        }
    }

    /// Repairs apply to what arrives exactly as to what is made here: whatever counts and lists a payload
    /// states, the summary that comes out keeps its promises.
    func testEverySummaryThatArrivesKeepsItsPromises() {
        var generator = SeededGenerator(seed: 0x5077)
        for _ in 0..<400 {
            let passed = Int.random(in: -50...50, using: &generator)
            let total = Int.random(in: -50...50, using: &generator)
            let listed = Int.random(in: 0...20, using: &generator)
            let ready = Bool.random(using: &generator)
            let identifiers: [WireTree] = (0..<listed).map { .string(String(repeating: "k", count: 1 + $0 * 9)) }
            let readiness: WireTree = .object(["isReady": .bool(ready), "passedCheckCount": .number(Double(passed)),
                                               "totalCheckCount": .number(Double(total)), "blockingCheckIDs": .list(identifiers)])
            let tree = WireModel.tree(for: Fixtures.envelope(.captureState(.inactive)))
                .setting(readiness, at: ["message", "state", "readiness"])
            guard case .success(let envelope) = Outcomes.decoding(data: tree.data), case .captureState(let state) = envelope.message else {
                XCTFail("refused \(tree.text())")
                continue
            }
            let summary = state.readiness
            XCTAssertGreaterThanOrEqual(summary.passedCheckCount, 0)
            XCTAssertLessThanOrEqual(summary.passedCheckCount, summary.totalCheckCount)
            XCTAssertEqual(summary.totalCheckCount, max(0, total))
            XCTAssertEqual(summary.failingCheckCount, summary.totalCheckCount - summary.passedCheckCount)
            XCTAssertEqual(summary.blockingCheckIDs.count, min(listed, WatchReadinessSummary.maximumBlockingChecks))
            XCTAssertTrue(summary.blockingCheckIDs.allSatisfy { $0.count <= WatchReadinessSummary.maximumIdentifierLength })
            XCTAssertEqual(summary.isReady, ready && listed == 0, "never ready while a blocking check is listed")
        }
    }
}
