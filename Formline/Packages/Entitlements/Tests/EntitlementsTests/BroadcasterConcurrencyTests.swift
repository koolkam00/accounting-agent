import XCTest
@testable import Entitlements

/// `EntitlementBroadcaster` is the one `@unchecked Sendable` class in the package (contract A.5: "only for a
/// lock-protected class"). These tests use it from many tasks at once and check what must hold afterwards,
/// whatever the interleaving was. No sleeps and no timing assumptions.
final class BroadcasterConcurrencyTests: XCTestCase {
    private func state(_ index: Int) -> EntitlementState {
        .pro(productID: ProProduct.annual.productID, expiresAt: Date(timeIntervalSince1970: TimeInterval(1_800_000_000 + index)))
    }

    /// A stream that is simply dropped (never read, its task never cancelled) stops being a subscriber.
    func testAnAbandonedStreamIsUnsubscribed() {
        let broadcaster = EntitlementBroadcaster(initial: .free)
        do {
            let abandoned = broadcaster.stream()
            XCTAssertEqual(broadcaster.subscriberCount, 1)
            _ = abandoned
        }
        XCTAssertEqual(broadcaster.subscriberCount, 0)
        for _ in 0..<100 { _ = broadcaster.stream() }
        XCTAssertEqual(broadcaster.subscriberCount, 0, "dropped streams do not pile up")
        broadcaster.publish(state(1))
        XCTAssertEqual(broadcaster.current, state(1))
    }

    /// The same through a provider: reading `updates` and throwing the stream away leaves nothing behind.
    func testDroppingAProvidersUpdatesStreamLeavesNoSubscriber() async throws {
        let provider = StaticEntitlementProvider()
        for _ in 0..<50 { _ = provider.updates }
        let kept = provider.updates
        _ = try await provider.purchase(productID: ProProduct.monthly.productID)
        let received = await take(2, from: kept)
        XCTAssertEqual(received.map(\.tier), [.free, .pro])
    }

    /// 64 readers take tickets in order and publish in a scrambled order from 64 tasks. Whatever happens, the
    /// latest state is the one read LAST (highest ticket), and results from older reads were dropped, not
    /// delivered late.
    func testConcurrentReadsNeverLeaveAnOlderResultAsTheLatest() async {
        for round in 0..<20 {
            let broadcaster = EntitlementBroadcaster()
            let stream = broadcaster.stream()
            let tickets = (0..<64).map { _ in broadcaster.makeTicket() }
            XCTAssertEqual(tickets, tickets.sorted(), "later tickets are larger")
            XCTAssertEqual(Set(tickets).count, 64)
            var random = ReviewRandom(seed: UInt64(round) + 1)
            let order = Array(0..<64).shuffled(using: &random)
            let accepted = await withTaskGroup(of: (Int, Bool).self, returning: [Int: Bool].self) { group in
                for index in order {
                    let ticket = tickets[index]
                    let value = state(index)
                    group.addTask { (index, broadcaster.publish(value, ticket: ticket)) }
                }
                var result: [Int: Bool] = [:]
                for await (index, wasAccepted) in group { result[index] = wasAccepted }
                return result
            }
            XCTAssertEqual(broadcaster.current, state(63), "round \(round)")
            XCTAssertEqual(accepted[63], true, "the newest read is always accepted")
            broadcaster.finish()
            let delivered = await drain(stream)
            // What subscribers saw is exactly the accepted results, each newer than the one before.
            let acceptedIndices = accepted.filter(\.value).keys.sorted()
            XCTAssertEqual(delivered, acceptedIndices.map(state), "round \(round)")
            XCTAssertEqual(delivered.last, state(63))
        }
    }

    /// Publishers, subscribers and cancellations all at once. Afterwards every stream that was read to its end
    /// saw a run of states with no repeats that ends on the final state, and nobody is left subscribed.
    func testPublishingSubscribingAndCancellingAtTheSameTime() async {
        for round in 0..<10 {
            let broadcaster = EntitlementBroadcaster(initial: .free)
            let publishCount = 200
            let toPublish = (1...publishCount).map(state)
            let sequences = await withTaskGroup(of: [EntitlementState]?.self, returning: [[EntitlementState]].self) { group in
                group.addTask {
                    for next in toPublish { broadcaster.publish(next) }
                    broadcaster.finish()
                    return nil
                }
                for _ in 0..<12 {
                    group.addTask {
                        let stream = broadcaster.stream()
                        return await drain(stream)
                    }
                }
                for _ in 0..<12 {
                    // Subscribers that give up straight away.
                    group.addTask {
                        let reader = Task { await drain(broadcaster.stream()) }
                        reader.cancel()
                        _ = await reader.value
                        return nil
                    }
                }
                var collected: [[EntitlementState]] = []
                for await sequence in group {
                    if let sequence { collected.append(sequence) }
                }
                return collected
            }
            XCTAssertEqual(sequences.count, 12)
            XCTAssertEqual(broadcaster.subscriberCount, 0, "round \(round)")
            XCTAssertEqual(broadcaster.current, state(publishCount))
            let published = [EntitlementState.free] + toPublish
            for sequence in sequences {
                // A stream opened after `finish()` is empty; any other is a gap-free tail of what was published,
                // from the state that was latest when it subscribed to the final one.
                guard let first = sequence.first else { continue }
                let startIndex = published.firstIndex(of: first)
                XCTAssertNotNil(startIndex)
                XCTAssertEqual(sequence, Array(published[(startIndex ?? 0)...]), "round \(round)")
            }
        }
    }
}
