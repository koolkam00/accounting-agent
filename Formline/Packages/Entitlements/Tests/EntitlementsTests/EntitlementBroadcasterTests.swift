import XCTest
@testable import Entitlements

final class EntitlementBroadcasterTests: XCTestCase {
    private let pro = EntitlementState.pro(productID: ProProduct.monthly.productID, expiresAt: nil)
    private let trial = EntitlementState.proTrial(productID: ProProduct.annual.productID, trialEndsAt: nil)

    func testANewStreamStartsWithTheLatestStateThenGetsEveryChange() async {
        let broadcaster = EntitlementBroadcaster(initial: .free)
        let stream = broadcaster.stream()
        broadcaster.publish(pro)
        broadcaster.publish(.free)
        broadcaster.finish()
        let received = await drain(stream)
        XCTAssertEqual(received, [.free, pro, .free])
    }

    func testAStreamWithNoKnownStateWaitsForTheFirstOne() async {
        let broadcaster = EntitlementBroadcaster()
        XCTAssertNil(broadcaster.current)
        let stream = broadcaster.stream()
        broadcaster.publish(trial)
        XCTAssertEqual(broadcaster.current, trial)
        broadcaster.finish()
        let received = await drain(stream)
        XCTAssertEqual(received, [trial])
    }

    func testPublishingTheSameStateAgainDoesNothing() async {
        let broadcaster = EntitlementBroadcaster(initial: .free)
        let stream = broadcaster.stream()
        broadcaster.publish(.free)
        broadcaster.publish(pro)
        broadcaster.publish(pro)
        broadcaster.finish()
        let received = await drain(stream)
        XCTAssertEqual(received, [.free, pro])
    }

    func testEverySubscriberGetsEveryChangeAndLateSubscribersGetTheLatest() async {
        let broadcaster = EntitlementBroadcaster(initial: .free)
        let first = broadcaster.stream()
        let second = broadcaster.stream()
        broadcaster.publish(pro)
        let late = broadcaster.stream()
        XCTAssertEqual(broadcaster.subscriberCount, 3)
        broadcaster.publish(trial)
        broadcaster.finish()
        let fromFirst = await drain(first)
        let fromSecond = await drain(second)
        let fromLate = await drain(late)
        XCTAssertEqual(fromFirst, [.free, pro, trial])
        XCTAssertEqual(fromSecond, [.free, pro, trial])
        XCTAssertEqual(fromLate, [pro, trial])
        XCTAssertEqual(broadcaster.subscriberCount, 0)
    }

    func testAResultFromAnOlderReadNeverOverwritesANewerOne() {
        let broadcaster = EntitlementBroadcaster()
        let olderRead = broadcaster.makeTicket()
        let newerRead = broadcaster.makeTicket()
        XCTAssertLessThan(olderRead, newerRead)

        // The newer read finishes first …
        XCTAssertTrue(broadcaster.publish(pro, ticket: newerRead))
        // … so the older read's stale answer is dropped.
        XCTAssertFalse(broadcaster.publish(.free, ticket: olderRead))
        XCTAssertEqual(broadcaster.current, pro)

        // The same ticket cannot publish twice either.
        XCTAssertFalse(broadcaster.publish(.free, ticket: newerRead))
        XCTAssertEqual(broadcaster.current, pro)
    }

    func testReadsThatFinishInOrderAreAllPublished() async {
        let broadcaster = EntitlementBroadcaster()
        let stream = broadcaster.stream()
        let first = broadcaster.makeTicket()
        XCTAssertTrue(broadcaster.publish(.free, ticket: first))
        let second = broadcaster.makeTicket()
        XCTAssertTrue(broadcaster.publish(pro, ticket: second))
        let third = broadcaster.makeTicket()
        XCTAssertTrue(broadcaster.publish(pro, ticket: third), "accepted even though the state did not change")
        broadcaster.finish()
        let received = await drain(stream)
        XCTAssertEqual(received, [.free, pro])
    }

    func testCancellingTheConsumerRemovesItsSubscription() async {
        let broadcaster = EntitlementBroadcaster(initial: .free)
        let stream = broadcaster.stream()
        XCTAssertEqual(broadcaster.subscriberCount, 1)

        let (received, receivedSignal) = AsyncStream<Void>.makeStream()
        let consumer = Task {
            var count = 0
            for await _ in stream {
                count += 1
                receivedSignal.yield()
            }
            return count
        }
        var signals = received.makeAsyncIterator()
        _ = await signals.next()   // the consumer has read the replayed state

        consumer.cancel()
        let count = await consumer.value
        XCTAssertEqual(count, 1)
        XCTAssertEqual(broadcaster.subscriberCount, 0)

        // Publishing with nobody listening is harmless.
        broadcaster.publish(pro)
        XCTAssertEqual(broadcaster.current, pro)
    }

    func testFinishEndsOpenStreamsAndLaterStreamsEndAtOnce() async {
        let broadcaster = EntitlementBroadcaster(initial: .free)
        let open = broadcaster.stream()
        broadcaster.finish()
        let fromOpen = await drain(open)
        XCTAssertEqual(fromOpen, [.free])

        let late = broadcaster.stream()
        let fromLate = await drain(late)
        XCTAssertEqual(fromLate, [])

        broadcaster.publish(pro)
        broadcaster.publish(pro, ticket: broadcaster.makeTicket())
        XCTAssertEqual(broadcaster.current, .free, "nothing is published after finish")
    }
}
