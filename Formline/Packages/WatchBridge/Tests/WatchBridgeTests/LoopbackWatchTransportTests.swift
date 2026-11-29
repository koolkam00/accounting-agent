import Core
import Foundation
import WatchBridge
import XCTest

/// The in-memory link for tests and the simulator: "pairs two endpoints".
///
/// No test here sleeps or polls. A test either reads a known number of envelopes that were already sent, or
/// closes the link and reads the stream to its end.
final class LoopbackWatchTransportTests: XCTestCase {
    // MARK: Delivery order

    func testEnvelopesArriveInTheOrderTheyWereSent() async throws {
        let (phone, watch) = LoopbackWatchTransport.makePair()
        let sent = Fixtures.envelopes(count: 200)
        for envelope in sent {
            try await phone.send(envelope)
        }
        phone.close()
        let received = await StreamReading.drain(watch.incoming)
        XCTAssertEqual(received, sent)
        XCTAssertEqual(received.map(\.id), sent.map(\.id))
    }

    func testTheOrderHoldsInTheOtherDirectionToo() async throws {
        let (phone, watch) = LoopbackWatchTransport.makePair()
        let sent = Fixtures.envelopes(count: 200, first: 1000)
        for envelope in sent {
            try await watch.send(envelope)
        }
        watch.close()
        let received = await StreamReading.drain(phone.incoming)
        XCTAssertEqual(received, sent)
    }

    func testEveryMessageArrivesUnchanged() async throws {
        let (phone, watch) = LoopbackWatchTransport.makePair()
        for envelope in Fixtures.everyEnvelope {
            try await phone.send(envelope)
        }
        phone.close()
        let received = await StreamReading.drain(watch.incoming)
        XCTAssertEqual(received, Fixtures.everyEnvelope)
    }

    func testTheTwoDirectionsDoNotMixAndNothingComesBackToItsSender() async throws {
        let (phone, watch) = LoopbackWatchTransport.makePair()
        let fromPhone = Fixtures.envelopes(count: 50)
        let fromWatch = Fixtures.envelopes(count: 50, first: 500)
        for index in 0..<50 {
            try await phone.send(fromPhone[index])
            try await watch.send(fromWatch[index])
        }
        phone.close()
        let atWatch = await StreamReading.drain(watch.incoming)
        let atPhone = await StreamReading.drain(phone.incoming)
        XCTAssertEqual(atWatch, fromPhone)
        XCTAssertEqual(atPhone, fromWatch)
    }

    /// "Envelopes wait in the receiver's inbox until they are read, so a test may send first and read afterwards."
    func testEnvelopesSentBeforeAnyoneReadsAreKept() async throws {
        let (phone, watch) = LoopbackWatchTransport.makePair()
        let sent = Fixtures.envelopes(count: 5)
        for envelope in sent {
            try await watch.send(envelope)
        }
        let firstThree = await StreamReading.next(3, from: phone.incoming)
        XCTAssertEqual(firstThree, Array(sent.prefix(3)))
        let lastTwo = await StreamReading.next(2, from: phone.incoming)
        XCTAssertEqual(lastTwo, Array(sent.suffix(2)), "reading continues where the last reader stopped")
    }

    func testAReaderThatIsAlreadyWaitingGetsEnvelopesInOrder() async throws {
        let (phone, watch) = LoopbackWatchTransport.makePair()
        let stream = phone.incoming
        let reader = Task { await StreamReading.drain(stream) }
        let sent = Fixtures.envelopes(count: 20)
        for envelope in sent {
            try await watch.send(envelope)
            await Task.yield()
        }
        watch.close()
        let received = await reader.value
        XCTAssertEqual(received, sent)
    }

    /// Several tasks sending at once: nothing is lost, nothing arrives twice, and each sender's own envelopes
    /// keep their order. (The order between senders is whatever order they reached the link in.)
    func testConcurrentSendersLoseNothingAndKeepTheirOwnOrder() async throws {
        let (phone, watch) = LoopbackWatchTransport.makePair()
        let senders = 8
        let perSender = 100
        try await withThrowingTaskGroup(of: Void.self) { group in
            for sender in 0..<senders {
                group.addTask {
                    for sequence in 0..<perSender {
                        try await phone.send(Fixtures.envelope(.checkpoint(.formCheck), number: sender * 1000 + sequence))
                    }
                }
            }
            try await group.waitForAll()
        }
        phone.close()
        let received = await StreamReading.drain(watch.incoming)
        XCTAssertEqual(received.count, senders * perSender)
        XCTAssertEqual(Set(received.map(\.id)).count, senders * perSender)
        for sender in 0..<senders {
            let expected = (0..<perSender).map { Fixtures.uuid(sender * 1000 + $0) }
            let own = received.map(\.id).filter { expected.contains($0) }
            XCTAssertEqual(own, expected, "sender \(sender)")
        }
    }

    // MARK: As a WatchTransport

    func testCopiesOfAnEndpointAreTheSameEndpoint() async throws {
        let (phone, watch) = LoopbackWatchTransport.makePair()
        let phoneCopy = phone
        try await phoneCopy.send(Fixtures.envelope(.checkpoint(.armed), number: 1))
        try await phone.send(Fixtures.envelope(.checkpoint(.recordingStarted), number: 2))
        phoneCopy.setReachable(false)
        XCTAssertFalse(phone.isReachable)
        XCTAssertFalse(watch.isReachable)
        phoneCopy.close()
        let received = await StreamReading.drain(watch.incoming)
        XCTAssertEqual(received.map(\.id), [Fixtures.uuid(1), Fixtures.uuid(2)])
    }

    func testSeparatePairsShareNothing() async throws {
        let (firstPhone, firstWatch) = LoopbackWatchTransport.makePair()
        let (secondPhone, secondWatch) = LoopbackWatchTransport.makePair()
        try await firstPhone.send(Fixtures.envelope(.checkpoint(.armed), number: 1))
        firstPhone.close()
        XCTAssertTrue(secondPhone.isReachable)
        try await secondPhone.send(Fixtures.envelope(.checkpoint(.armed), number: 2))
        secondPhone.close()
        let atFirst = await StreamReading.drain(firstWatch.incoming)
        let atSecond = await StreamReading.drain(secondWatch.incoming)
        XCTAssertEqual(atFirst.map(\.id), [Fixtures.uuid(1)])
        XCTAssertEqual(atSecond.map(\.id), [Fixtures.uuid(2)])
    }

    func testAnEndpointWorksBehindTheProtocol() async throws {
        let pair = LoopbackWatchTransport.makePair()
        let phone: any WatchTransport = pair.phone
        let watch: any WatchTransport = pair.watch
        XCTAssertTrue(phone.isReachable)
        try await watch.send(Fixtures.envelope(.remoteCommand(.start), number: 3))
        let received = await StreamReading.next(1, from: phone.incoming)
        XCTAssertEqual(received.map(\.message), [.remoteCommand(.start)])
    }

    /// The convenience on `WatchTransport` stamps the envelope from an injected clock, never the wall clock.
    func testSendingAMessageStampsItWithTheInjectedClock() async throws {
        let (phone, watch) = LoopbackWatchTransport.makePair()
        let clock = ManualDateProvider(Fixtures.sentAt)
        let first = try await watch.send(.remoteCommand(.arm), id: Fixtures.uuid(1), clock: clock)
        clock.advance(by: 3)
        let second = try await watch.send(.remoteCommand(.start), id: Fixtures.uuid(2), clock: clock)
        try await watch.send(.remoteCommand(.stop), clock: clock)
        watch.close()

        XCTAssertEqual(first, WatchEnvelope(id: Fixtures.uuid(1), sentAt: Fixtures.sentAt, message: .remoteCommand(.arm)))
        XCTAssertEqual(second, WatchEnvelope(id: Fixtures.uuid(2), sentAt: Fixtures.sentAt.addingTimeInterval(3), message: .remoteCommand(.start)))
        let received = await StreamReading.drain(phone.incoming)
        XCTAssertEqual(Array(received.prefix(2)), [first, second])
        XCTAssertEqual(received.count, 3)
        XCTAssertEqual(received.last?.message, .remoteCommand(.stop))
        XCTAssertEqual(received.last?.sentAt, Fixtures.sentAt.addingTimeInterval(3))
        XCTAssertEqual(Set(received.map(\.id)).count, 3, "an envelope sent without an identifier gets its own")
    }

    func testAMessageThatCouldNotBeSentThrowsFromTheConvenienceToo() async {
        let (phone, _) = LoopbackWatchTransport.makePair(isReachable: false)
        let clock = ManualDateProvider(Fixtures.sentAt)
        let refused = await transportError { try await phone.send(.checkpoint(.armed), clock: clock) }
        XCTAssertEqual(refused, .notReachable)
    }

    /// The whole trip a real link will make: encode, carry, decode.
    func testEnvelopesCanCrossTheLinkInTheirWireFormAndBack() async throws {
        let (phone, watch) = LoopbackWatchTransport.makePair()
        for envelope in Fixtures.everyEnvelope {
            let arrived = try WatchEnvelope.decode(data: envelope.encodedData())
            try await phone.send(arrived)
        }
        phone.close()
        let received = await StreamReading.drain(watch.incoming)
        XCTAssertEqual(received, Fixtures.everyEnvelope)
    }
}
