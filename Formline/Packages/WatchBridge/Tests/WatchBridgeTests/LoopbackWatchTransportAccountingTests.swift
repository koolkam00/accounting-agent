import Core
import Foundation
import WatchBridge
import XCTest

/// The loopback link under load from both ends at once, checked by bookkeeping: every `send` that returned
/// normally put exactly one envelope in the other end's stream, every `send` that threw put none, and each
/// sender's envelopes kept their order. "Nothing is ever dropped silently."
///
/// Nothing here sleeps or polls a clock. Tasks give way to each other with `Task.yield()` only.
final class LoopbackWatchTransportAccountingTests: XCTestCase {
    private struct Tally: Sendable {
        /// Identifiers of the envelopes whose `send` returned normally, in sending order.
        var accepted: [UUID] = []
        /// What each `send` was told, in sending order: `nil` for accepted.
        var outcomes: [WatchTransportError?] = []
        /// Sends that threw something that is not a `WatchTransportError`.
        var other = 0

        var refused: [WatchTransportError] { outcomes.compactMap { $0 } }
    }

    /// Sends `count` numbered envelopes from one endpoint and records what happened to each.
    private static func sendAll(from endpoint: LoopbackWatchTransport, first: Int, count: Int) async -> Tally {
        var tally = Tally()
        for offset in 0..<count {
            let envelope = Fixtures.envelope(.checkpoint(.formCheck), number: first + offset)
            do {
                try await endpoint.send(envelope)
                tally.accepted.append(envelope.id)
                tally.outcomes.append(nil)
            } catch let error as WatchTransportError {
                tally.outcomes.append(error)
            } catch {
                tally.other += 1
            }
            if offset % 7 == 0 { await Task.yield() }
        }
        return tally
    }

    private static let sendersPerEnd = 4
    private static let perSender = 250

    /// Runs senders on both ends while `disturbance` runs alongside them, then closes the link and returns
    /// what each end received and what each sender was told. Sender `n` of the phone uses numbers from
    /// `n * 1000`, sender `n` of the Watch from `30000 + n * 1000`.
    private func exchange(bufferLimit: Int, disturbance: @escaping @Sendable (LoopbackWatchTransport) async -> Void)
        async -> (atWatch: [UUID], atPhone: [UUID], phoneTallies: [Tally], watchTallies: [Tally]) {
        let (phone, watch) = LoopbackWatchTransport.makePair(bufferLimit: bufferLimit)
        let tallies = await withTaskGroup(of: (fromPhone: Bool, sender: Int, tally: Tally)?.self) { group in
            for sender in 0..<Self.sendersPerEnd {
                group.addTask { (true, sender, await Self.sendAll(from: phone, first: sender * 1000, count: Self.perSender)) }
                group.addTask { (false, sender, await Self.sendAll(from: watch, first: 30_000 + sender * 1000, count: Self.perSender)) }
            }
            group.addTask {
                await disturbance(phone)
                return nil
            }
            var phoneTallies = [Tally](repeating: Tally(), count: Self.sendersPerEnd)
            var watchTallies = [Tally](repeating: Tally(), count: Self.sendersPerEnd)
            for await result in group {
                guard let result else { continue }
                if result.fromPhone { phoneTallies[result.sender] = result.tally } else { watchTallies[result.sender] = result.tally }
            }
            return (phoneTallies, watchTallies)
        }
        phone.close()
        let atWatch = await StreamReading.drain(watch.incoming).map(\.id)
        let atPhone = await StreamReading.drain(phone.incoming).map(\.id)
        return (atWatch, atPhone, tallies.0, tallies.1)
    }

    /// Checks one direction: what arrived is exactly what was accepted, once each, in each sender's order.
    private func assertBooksBalance(received: [UUID], tallies: [Tally], allowed: Set<WatchTransportError>, _ note: String,
                                    file: StaticString = #filePath, line: UInt = #line) {
        let accepted = tallies.flatMap(\.accepted)
        XCTAssertEqual(received.count, accepted.count, "\(note): as many arrived as were accepted", file: file, line: line)
        XCTAssertEqual(Set(received).count, received.count, "\(note): nothing arrived twice", file: file, line: line)
        XCTAssertEqual(Set(received), Set(accepted), "\(note): what arrived is what was accepted", file: file, line: line)
        for (sender, tally) in tallies.enumerated() {
            let own = Set(tally.accepted)
            XCTAssertEqual(received.filter { own.contains($0) }, tally.accepted, "\(note): sender \(sender) kept its order", file: file, line: line)
            XCTAssertEqual(tally.outcomes.count, Self.perSender, "\(note): every send was answered", file: file, line: line)
            XCTAssertEqual(tally.other, 0, "\(note): only transport errors are thrown", file: file, line: line)
            XCTAssertTrue(Set(tally.refused).isSubset(of: allowed), "\(note): sender \(sender) was told \(Set(tally.refused))", file: file, line: line)
        }
    }

    func testWithTheLinkUpEverythingSentFromBothEndsArrivesOnce() async {
        let result = await exchange(bufferLimit: 10_000) { _ in }
        assertBooksBalance(received: result.atWatch, tallies: result.phoneTallies, allowed: [], "to the Watch")
        assertBooksBalance(received: result.atPhone, tallies: result.watchTallies, allowed: [], "to the iPhone")
        XCTAssertEqual(result.atWatch.count, Self.sendersPerEnd * Self.perSender)
        XCTAssertEqual(result.atPhone.count, Self.sendersPerEnd * Self.perSender)
    }

    /// The Watch drifting in and out of range while both sides talk: a refused envelope never turns up later,
    /// an accepted one always does, and the only reason given is `notReachable`.
    func testWhileTheLinkGoesUpAndDownEverySendIsEitherDeliveredOrRefused() async {
        let result = await exchange(bufferLimit: 10_000) { phone in
            for round in 0..<400 {
                phone.setReachable(round % 2 == 1)
                await Task.yield()
            }
            phone.setReachable(true)
        }
        assertBooksBalance(received: result.atWatch, tallies: result.phoneTallies, allowed: [.notReachable], "to the Watch")
        assertBooksBalance(received: result.atPhone, tallies: result.watchTallies, allowed: [.notReachable], "to the iPhone")
    }

    /// Inboxes far too small for the traffic: senders are told `receiverBackedUp`, and exactly the envelopes
    /// that were accepted are there to read afterwards.
    func testWithSmallInboxesTheOverflowIsRefusedNotLost() async {
        let result = await exchange(bufferLimit: 64) { _ in }
        assertBooksBalance(received: result.atWatch, tallies: result.phoneTallies, allowed: [.receiverBackedUp], "to the Watch")
        assertBooksBalance(received: result.atPhone, tallies: result.watchTallies, allowed: [.receiverBackedUp], "to the iPhone")
        XCTAssertEqual(result.atWatch.count, 64, "nobody was reading, so the inbox filled to its limit and no further")
        XCTAssertEqual(result.atPhone.count, 64)
        XCTAssertEqual(result.phoneTallies.flatMap(\.refused).count, Self.sendersPerEnd * Self.perSender - 64)
    }

    /// The link closing in the middle of the traffic, early or late: whatever was accepted before the close is
    /// still read after it, and everything after is refused as `closed`.
    func testAClosePartWayThroughLosesNothingThatWasAccepted() async {
        for yieldsBeforeClosing in [0, 3, 12, 40] {
            let result = await exchange(bufferLimit: 10_000) { phone in
                for _ in 0..<yieldsBeforeClosing { await Task.yield() }
                phone.close()
            }
            assertBooksBalance(received: result.atWatch, tallies: result.phoneTallies, allowed: [.closed], "to the Watch")
            assertBooksBalance(received: result.atPhone, tallies: result.watchTallies, allowed: [.closed], "to the iPhone")
            for tally in result.phoneTallies + result.watchTallies {
                // "For good": once a sender has been told `closed`, none of its later envelopes was accepted.
                let firstRefusal = tally.outcomes.firstIndex { $0 != nil } ?? tally.outcomes.count
                XCTAssertTrue(tally.outcomes[firstRefusal...].allSatisfy { $0 == .closed }, "\(tally.outcomes[firstRefusal...].prefix(5))")
            }
        }
    }

    /// A reader working alongside the senders through a small inbox: a sender that is told `receiverBackedUp`
    /// gives way and tries again, and in the end everything arrives once and in each sender's order.
    func testSendersThatTryAgainGetEverythingThroughASmallInbox() async {
        let (phone, watch) = LoopbackWatchTransport.makePair(bufferLimit: 8)
        let senders = 3
        let perSender = 120
        let stream = watch.incoming
        let reader = Task { await StreamReading.next(senders * perSender, from: stream) }
        let gaveUp = await withTaskGroup(of: Int.self) { group in
            for sender in 0..<senders {
                group.addTask {
                    // Giving way this many times in all without getting anywhere means the reader is not being
                    // served: the sender stops and the test fails, instead of waiting for ever.
                    var patience = 5_000_000
                    for sequence in 0..<perSender {
                        let envelope = Fixtures.envelope(.liveForm(.empty), number: sender * 1000 + sequence)
                        var delivered = false
                        while !delivered {
                            switch await transportError({ try await phone.send(envelope) }) {
                            case nil:
                                delivered = true
                            case .receiverBackedUp? where patience > 0:
                                patience -= 1
                                await Task.yield()
                            default:
                                return perSender - sequence
                            }
                        }
                    }
                    return 0
                }
            }
            var total = 0
            for await abandoned in group { total += abandoned }
            return total
        }
        XCTAssertEqual(gaveUp, 0, "every envelope got through in the end")
        phone.close()
        let received = await reader.value.map(\.id)
        XCTAssertEqual(received.count, senders * perSender)
        XCTAssertEqual(Set(received).count, senders * perSender)
        for sender in 0..<senders {
            let expected = (0..<perSender).map { Fixtures.uuid(sender * 1000 + $0) }
            let own = Set(expected)
            XCTAssertEqual(received.filter { own.contains($0) }, expected, "sender \(sender)")
        }
    }
}
