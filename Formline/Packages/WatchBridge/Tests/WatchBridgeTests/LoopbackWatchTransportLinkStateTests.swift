import Core
import Foundation
import WatchBridge
import XCTest

/// The loopback link going out of reach, closing, and filling up. As in `LoopbackWatchTransportTests`,
/// nothing here sleeps or polls.
final class LoopbackWatchTransportLinkStateTests: XCTestCase {
    // MARK: Reachability

    func testAPairStartsReachableAndBothEndsAgree() {
        let (phone, watch) = LoopbackWatchTransport.makePair()
        XCTAssertTrue(phone.isReachable)
        XCTAssertTrue(watch.isReachable)
        XCTAssertEqual(phone.role, .phone)
        XCTAssertEqual(watch.role, .watch)
        XCTAssertEqual(LoopbackWatchTransport.Role.allCases, [.phone, .watch])

        watch.setReachable(false)
        XCTAssertFalse(phone.isReachable)
        XCTAssertFalse(watch.isReachable)
        phone.setReachable(true)
        XCTAssertTrue(phone.isReachable)
        XCTAssertTrue(watch.isReachable)
    }

    func testAPairCanStartOutOfReach() async throws {
        let (phone, watch) = LoopbackWatchTransport.makePair(isReachable: false)
        XCTAssertFalse(phone.isReachable)
        XCTAssertFalse(watch.isReachable)
        let refused = await transportError { try await phone.send(Fixtures.envelope(.remoteCommand(.arm))) }
        XCTAssertEqual(refused, .notReachable)
        watch.setReachable(true)
        try await phone.send(Fixtures.envelope(.remoteCommand(.arm), number: 1))
        phone.close()
        let received = await StreamReading.drain(watch.incoming)
        XCTAssertEqual(received.map(\.id), [Fixtures.uuid(1)])
    }

    func testWhileOutOfReachNothingIsDeliveredAndTheSenderIsTold() async throws {
        let (phone, watch) = LoopbackWatchTransport.makePair()
        try await watch.send(Fixtures.envelope(.remoteCommand(.arm), number: 1))

        phone.setReachable(false)
        for number in 2...4 {
            let fromWatch = await transportError { try await watch.send(Fixtures.envelope(.remoteCommand(.start), number: number)) }
            XCTAssertEqual(fromWatch, .notReachable)
            let fromPhone = await transportError { try await phone.send(Fixtures.envelope(.checkpoint(.armed), number: number)) }
            XCTAssertEqual(fromPhone, .notReachable)
        }

        phone.setReachable(true)
        try await watch.send(Fixtures.envelope(.remoteCommand(.stop), number: 5))
        watch.close()

        let atPhone = await StreamReading.drain(phone.incoming)
        XCTAssertEqual(atPhone.map(\.id), [Fixtures.uuid(1), Fixtures.uuid(5)], "what was refused is not delivered later")
        let atWatch = await StreamReading.drain(watch.incoming)
        XCTAssertEqual(atWatch, [])
    }

    // MARK: Closing

    func testClosingEndsBothStreamsAfterWhatWasAlreadyDelivered() async throws {
        let (phone, watch) = LoopbackWatchTransport.makePair()
        try await phone.send(Fixtures.envelope(.checkpoint(.armed), number: 1))
        try await watch.send(Fixtures.envelope(.remoteCommand(.start), number: 2))
        watch.close()

        XCTAssertFalse(phone.isReachable)
        XCTAssertFalse(watch.isReachable)
        let atWatch = await StreamReading.drain(watch.incoming)
        let atPhone = await StreamReading.drain(phone.incoming)
        XCTAssertEqual(atWatch.map(\.id), [Fixtures.uuid(1)])
        XCTAssertEqual(atPhone.map(\.id), [Fixtures.uuid(2)])
    }

    func testAClosedLinkTakesNothingAndCannotBeReopened() async {
        let (phone, watch) = LoopbackWatchTransport.makePair()
        phone.close()
        phone.close()
        watch.close()
        phone.setReachable(true)
        XCTAssertFalse(phone.isReachable)
        XCTAssertFalse(watch.isReachable)
        let fromPhone = await transportError { try await phone.send(Fixtures.envelope(.checkpoint(.armed))) }
        let fromWatch = await transportError { try await watch.send(Fixtures.envelope(.remoteCommand(.start))) }
        XCTAssertEqual(fromPhone, .closed)
        XCTAssertEqual(fromWatch, .closed)
        let atWatch = await StreamReading.drain(watch.incoming)
        let atPhone = await StreamReading.drain(phone.incoming)
        XCTAssertEqual(atWatch, [])
        XCTAssertEqual(atPhone, [])
    }

    /// Closed wins over out of reach: a link that is both will never come back, and the sender is told so.
    func testALinkThatIsBothOutOfReachAndClosedReportsClosed() async {
        let (phone, watch) = LoopbackWatchTransport.makePair(isReachable: false)
        let before = await transportError { try await phone.send(Fixtures.envelope(.checkpoint(.armed))) }
        XCTAssertEqual(before, .notReachable)
        watch.close()
        let after = await transportError { try await phone.send(Fixtures.envelope(.checkpoint(.armed))) }
        XCTAssertEqual(after, .closed)
        XCTAssertFalse(phone.isReachable)
    }

    /// "`.closed` … once the other end stopped reading."
    func testAReaderThatGoesAwayEndsItsDirection() async throws {
        let (phone, watch) = LoopbackWatchTransport.makePair()
        let stream = watch.incoming
        let reader = Task { await StreamReading.drain(stream) }
        reader.cancel()
        _ = await reader.value

        let toWatch = await transportError { try await phone.send(Fixtures.envelope(.checkpoint(.armed))) }
        XCTAssertEqual(toWatch, .closed)

        // The other direction still works.
        try await watch.send(Fixtures.envelope(.remoteCommand(.cancel), number: 9))
        let atPhone = await StreamReading.next(1, from: phone.incoming)
        XCTAssertEqual(atPhone.map(\.id), [Fixtures.uuid(9)])
    }

    func testWhenBothEndpointsAreGoneAWaitingStreamEnds() async {
        func streamOfAnAbandonedPair() -> AsyncStream<WatchEnvelope> {
            let (_, watch) = LoopbackWatchTransport.makePair()
            return watch.incoming
        }
        let received = await StreamReading.drain(streamOfAnAbandonedPair())
        XCTAssertEqual(received, [])
    }

    // MARK: A full inbox

    /// "Nothing is ever dropped silently: when an inbox is full the sender gets `receiverBackedUp`."
    func testAFullInboxRefusesTheSenderAndKeepsWhatItHolds() async throws {
        let (phone, watch) = LoopbackWatchTransport.makePair(bufferLimit: 3)
        for number in 1...3 {
            try await phone.send(Fixtures.envelope(.checkpoint(.formCheck), number: number))
        }
        let fourth = await transportError { try await phone.send(Fixtures.envelope(.checkpoint(.formCheck), number: 4)) }
        XCTAssertEqual(fourth, .receiverBackedUp)
        XCTAssertTrue(phone.isReachable, "a slow reader is not an unreachable one")

        // The other direction has its own inbox.
        try await watch.send(Fixtures.envelope(.remoteCommand(.stop), number: 50))

        let first = await StreamReading.next(1, from: watch.incoming)
        XCTAssertEqual(first.map(\.id), [Fixtures.uuid(1)])
        try await phone.send(Fixtures.envelope(.checkpoint(.formCheck), number: 5))
        phone.close()
        let rest = await StreamReading.drain(watch.incoming)
        XCTAssertEqual(rest.map(\.id), [Fixtures.uuid(2), Fixtures.uuid(3), Fixtures.uuid(5)], "the refused envelope is the only one missing")
    }

    /// The iPhone's inbox follows the same rule as the Watch's.
    func testAFullInboxIsRefusedInTheOtherDirectionToo() async throws {
        let (phone, watch) = LoopbackWatchTransport.makePair(bufferLimit: 2)
        try await watch.send(Fixtures.envelope(.remoteCommand(.arm), number: 1))
        try await watch.send(Fixtures.envelope(.remoteCommand(.start), number: 2))
        let third = await transportError { try await watch.send(Fixtures.envelope(.remoteCommand(.stop), number: 3)) }
        XCTAssertEqual(third, .receiverBackedUp)
        watch.close()
        let atPhone = await StreamReading.drain(phone.incoming)
        XCTAssertEqual(atPhone.map(\.id), [Fixtures.uuid(1), Fixtures.uuid(2)], "the oldest are kept, the newcomer is turned away")
    }

    func testTheDefaultInboxHoldsItsLimitExactly() async throws {
        XCTAssertEqual(LoopbackWatchTransport.defaultBufferLimit, 1024)
        let (phone, watch) = LoopbackWatchTransport.makePair()
        for number in 0..<1024 {
            try await phone.send(Fixtures.envelope(.liveForm(.empty), number: number))
        }
        let overflow = await transportError { try await phone.send(Fixtures.envelope(.liveForm(.empty), number: 5000)) }
        XCTAssertEqual(overflow, .receiverBackedUp)
        phone.close()
        let received = await StreamReading.drain(watch.incoming)
        XCTAssertEqual(received.count, 1024)
    }

    func testABufferLimitBelowOneCountsAsOne() async throws {
        for limit in [0, -5, Int.min] {
            let (phone, watch) = LoopbackWatchTransport.makePair(bufferLimit: limit)
            try await phone.send(Fixtures.envelope(.checkpoint(.armed), number: 1))
            let second = await transportError { try await phone.send(Fixtures.envelope(.checkpoint(.armed), number: 2)) }
            XCTAssertEqual(second, .receiverBackedUp, "limit \(limit)")
            phone.close()
            let received = await StreamReading.drain(watch.incoming)
            XCTAssertEqual(received.map(\.id), [Fixtures.uuid(1)])
        }
    }
}
