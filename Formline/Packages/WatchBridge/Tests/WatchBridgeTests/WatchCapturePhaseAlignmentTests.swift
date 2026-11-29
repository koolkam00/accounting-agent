import Foundation
import WatchBridge
import XCTest

/// WatchBridge may depend on Core only (contract B2), so it repeats two vocabularies that belong to CaptureKit:
/// the states of the capture flow and the identifiers of the live checks. CaptureKit says of its own tokens
/// that they are "for mapping to the Watch's capture phases" and "what the Watch readiness summary carries".
///
/// These tests read CaptureKit's source as text (this package cannot import it) and hold the two sides
/// together. They skip where the sibling package is not on disk.
final class WatchCapturePhaseAlignmentTests: XCTestCase {
    /// A file of the CaptureKit package next to this one, or a skip when it is not there.
    private func captureKitSource(_ relativePath: String) throws -> String {
        let url = PackageFiles.root()
            .deletingLastPathComponent()
            .appendingPathComponent("CaptureKit/Sources/CaptureKit/" + relativePath, isDirectory: false)
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw XCTSkip("CaptureKit is not next to this package at \(url.path)")
        }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        return String(decoding: try handle.readToEnd() ?? Data(), as: UTF8.self)
    }

    /// Every state of the capture flow has a phase with the same token, so the app's translation is
    /// `WatchCapturePhase(rawValue: state.name)` and never comes back empty. `inactive` is the one phase the
    /// flow does not have (the iPhone is not on the capture screen at all).
    func testEveryCaptureFlowStateHasAPhaseWithTheSameToken() throws {
        let source = try captureKitSource("Flow/CaptureFlowState.swift")
        // The lines of `CaptureFlowState.name`:  case .checking: "checking"
        let tokens = source.matches(of: #/case \.(\w+): "(\w+)"/#).map { (state: String($0.1), token: String($0.2)) }
        XCTAssertGreaterThanOrEqual(tokens.count, 6, "the scan no longer finds the tokens of CaptureFlowState.name")
        for entry in tokens {
            XCTAssertEqual(entry.state, entry.token, "CaptureKit names the state by its own token")
            XCTAssertNotNil(WatchCapturePhase(rawValue: entry.token), "capture flow state '\(entry.token)' has no Watch phase")
        }
        XCTAssertEqual(Set(WatchCapturePhase.allCases.map(\.rawValue)), Set(tokens.map(\.token)).union(["inactive"]),
                       "the phases are the capture flow's states plus `inactive`, nothing more")
        XCTAssertNil(tokens.first { $0.token == "inactive" }, "`inactive` must stay free for the Watch's own use")
    }

    /// The contract's five (B5: "setup → calibrating → armed → recording → reviewing") are all there and in
    /// that order.
    func testTheContractsFiveStatesKeepTheirOrder() {
        let order = WatchCapturePhase.allCases
        let positions = [WatchCapturePhase.setup, .calibrating, .armed, .recording, .reviewing].compactMap { order.firstIndex(of: $0) }
        XCTAssertEqual(positions.count, 5)
        XCTAssertEqual(positions, positions.sorted())
        XCTAssertEqual(order.first, .inactive)
    }

    /// The live-check identifiers travel as opaque strings. Each one must survive the summary's limits
    /// unchanged, or two different checks could arrive looking alike.
    func testEveryLiveCheckIdentifierFitsInASummaryUnchanged() throws {
        let source = try captureKitSource("LiveChecks/LiveCheckID.swift")
        // The cases of `LiveCheckID`: one per line, at the first level of the enum (nested enums sit deeper).
        let identifiers = source.components(separatedBy: "\n").compactMap { line in
            line.wholeMatch(of: #/    case (\w+)/#).map { String($0.1) }
        }
        XCTAssertGreaterThanOrEqual(identifiers.count, 8, "the scan no longer finds the cases of LiveCheckID")
        XCTAssertEqual(Set(identifiers).count, identifiers.count)
        for identifier in identifiers {
            XCTAssertLessThanOrEqual(identifier.count, WatchReadinessSummary.maximumIdentifierLength, identifier)
            XCTAssertTrue(identifier.unicodeScalars.allSatisfy(\.isASCII), identifier)
        }

        // Even with every check blocking at once, a summary is small and makes the trip whole.
        let summary = WatchReadinessSummary(isReady: false, passedCheckCount: 0, totalCheckCount: identifiers.count, blockingCheckIDs: identifiers)
        XCTAssertEqual(summary.blockingCheckIDs, Array(identifiers.prefix(WatchReadinessSummary.maximumBlockingChecks)),
                       "most important first: the first eight, uncut")
        let envelope = WatchEnvelope(id: Fixtures.id, sentAt: Fixtures.sentAt,
                                     message: .captureState(WatchCaptureState(phase: .checking, readiness: summary)))
        let data = try envelope.encodedData()
        XCTAssertLessThan(data.count, 1024)
        XCTAssertEqual(try WatchEnvelope.decode(data: data), envelope)
    }
}
