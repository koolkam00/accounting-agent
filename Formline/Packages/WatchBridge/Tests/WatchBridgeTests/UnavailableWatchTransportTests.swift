import Core
import Foundation
import WatchBridge
import XCTest

/// "`UnavailableWatchTransport` (the MVP default)": nothing is sent and nothing arrives.
final class UnavailableWatchTransportTests: XCTestCase {
    func testItIsNeverReachable() {
        let transport = UnavailableWatchTransport()
        XCTAssertFalse(transport.isReachable)
        XCTAssertFalse(transport.isReachable)
    }

    func testSendingAnyMessageThrowsUnavailable() async {
        let transport = UnavailableWatchTransport()
        for envelope in Fixtures.everyEnvelope {
            let refused = await transportError { try await transport.send(envelope) }
            XCTAssertEqual(refused, .unavailable, "\(envelope.message)")
        }
        XCTAssertFalse(transport.isReachable, "trying to send changes nothing")
    }

    func testSendingThroughTheConvenienceThrowsUnavailableToo() async {
        let transport = UnavailableWatchTransport()
        let clock = ManualDateProvider(Fixtures.sentAt)
        for message in Fixtures.oneOfEachKind {
            let refused = await transportError { try await transport.send(message, clock: clock) }
            XCTAssertEqual(refused, .unavailable)
        }
    }

    /// Reading the stream returns at once with nothing, so a listener written for the real link does not hang.
    func testTheIncomingStreamHasAlreadyEnded() async {
        let transport = UnavailableWatchTransport()
        let received = await StreamReading.drain(transport.incoming)
        XCTAssertEqual(received, [])
        let again = await StreamReading.drain(transport.incoming)
        XCTAssertEqual(again, [], "every stream it hands out has ended")

        var iterator = transport.incoming.makeAsyncIterator()
        let first = await iterator.next()
        XCTAssertNil(first)
    }

    func testNothingArrivesEvenAfterSendAttempts() async {
        let transport = UnavailableWatchTransport()
        _ = await transportError { try await transport.send(Fixtures.envelope(.remoteCommand(.start))) }
        let received = await StreamReading.drain(transport.incoming)
        XCTAssertEqual(received, [])
    }

    func testItBehavesTheSameBehindTheProtocol() async {
        let transport: any WatchTransport = UnavailableWatchTransport()
        XCTAssertFalse(transport.isReachable)
        let refused = await transportError { try await transport.send(Fixtures.envelope(.checkpoint(.armed))) }
        XCTAssertEqual(refused, .unavailable)
        let received = await StreamReading.drain(transport.incoming)
        XCTAssertEqual(received, [])
    }

    /// "It has no stored state and takes no flags, so no flag can make it do anything."
    func testItHasNoStoredState() {
        XCTAssertEqual(MemoryLayout<UnavailableWatchTransport>.size, 0)
        XCTAssertTrue(Mirror(reflecting: UnavailableWatchTransport()).children.isEmpty)
    }

    func testTheTransportErrorsAreDistinct() {
        XCTAssertEqual(WatchTransportError.allCases, [.unavailable, .notReachable, .closed, .receiverBackedUp])
        XCTAssertEqual(Set(WatchTransportError.allCases).count, 4)
    }
}
