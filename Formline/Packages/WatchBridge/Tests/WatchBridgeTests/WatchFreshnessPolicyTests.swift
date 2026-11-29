import Foundation
import WatchBridge
import XCTest

/// "An envelope is fresh when the receiver's clock and the envelope's `sentAt` differ by no more than the
/// lifetime of its kind, in either direction."
final class WatchFreshnessPolicyTests: XCTestCase {
    private let policy = WatchFreshnessPolicy()

    private func envelope(_ message: WatchMessage) -> WatchEnvelope {
        WatchEnvelope(id: Fixtures.id, sentAt: Fixtures.sentAt, message: message)
    }

    private func now(_ secondsAfterSending: TimeInterval) -> Date {
        Fixtures.sentAt.addingTimeInterval(secondsAfterSending)
    }

    func testTheDefaultLifetimes() {
        XCTAssertEqual(policy.remoteCommandLifetime, 5)
        XCTAssertEqual(policy.checkpointLifetime, 5)
        XCTAssertEqual(policy.liveFormLifetime, 10)
        XCTAssertEqual(policy.lifetime(for: .remoteCommand), 5)
        XCTAssertEqual(policy.lifetime(for: .checkpoint), 5)
        XCTAssertEqual(policy.lifetime(for: .liveForm), 10)
        XCTAssertNil(policy.lifetime(for: .captureState), "a capture state does not expire")
    }

    /// "A late `start` must not begin a recording."
    func testARemoteCommandExpires() {
        for command in WatchRemoteCommand.allCases {
            let sent = envelope(.remoteCommand(command))
            XCTAssertTrue(policy.isFresh(sent, at: now(0)))
            XCTAssertTrue(policy.isFresh(sent, at: now(4.75)))
            XCTAssertTrue(policy.isFresh(sent, at: now(5)), "the limit itself is still fresh")
            XCTAssertFalse(policy.isFresh(sent, at: now(5.25)))
            XCTAssertFalse(policy.isFresh(sent, at: now(30)))
            XCTAssertFalse(policy.isFresh(sent, at: now(86_400)))
        }
    }

    func testACheckpointExpires() {
        for kind in WatchCheckpointKind.allCases {
            let sent = envelope(.checkpoint(kind))
            XCTAssertTrue(policy.isFresh(sent, at: now(5)))
            XCTAssertFalse(policy.isFresh(sent, at: now(5.25)))
        }
    }

    func testALiveReadingExpiresLater() {
        let sent = envelope(.liveForm(LiveFormSample(cadenceStepsPerMinute: 172)))
        XCTAssertTrue(policy.isFresh(sent, at: now(5.25)))
        XCTAssertTrue(policy.isFresh(sent, at: now(10)))
        XCTAssertFalse(policy.isFresh(sent, at: now(10.25)))
    }

    /// "A capture state does not: the newest one is always the best knowledge there is, however old."
    func testACaptureStateNeverExpires() {
        let sent = envelope(.captureState(.inactive))
        for seconds: TimeInterval in [0, 5.25, 3600, 31_536_000, -3600] {
            XCTAssertTrue(policy.isFresh(sent, at: now(seconds)), "\(seconds)")
        }
    }

    /// "A message stamped further in the future than that is not acted on either."
    func testAMessageFromTheFutureIsJudgedTheSameWay() {
        let sent = envelope(.remoteCommand(.start))
        XCTAssertTrue(policy.isFresh(sent, at: now(-1)), "the sender's clock is a second ahead")
        XCTAssertTrue(policy.isFresh(sent, at: now(-5)))
        XCTAssertFalse(policy.isFresh(sent, at: now(-5.25)))
        XCTAssertFalse(policy.isFresh(sent, at: now(-3600)))
    }

    func testEveryMessageIsFreshTheMomentItIsSent() {
        for sent in Fixtures.everyEnvelope {
            XCTAssertTrue(policy.isFresh(sent, at: sent.sentAt), "\(sent.message)")
        }
    }

    func testLifetimesCanBeChanged() {
        var strict = WatchFreshnessPolicy(remoteCommandLifetime: 1, checkpointLifetime: 2, liveFormLifetime: 3)
        XCTAssertFalse(strict.isFresh(envelope(.remoteCommand(.start)), at: now(1.5)))
        XCTAssertTrue(strict.isFresh(envelope(.checkpoint(.armed)), at: now(1.5)))
        XCTAssertFalse(strict.isFresh(envelope(.checkpoint(.armed)), at: now(2.5)))
        XCTAssertTrue(strict.isFresh(envelope(.liveForm(.empty)), at: now(2.5)))
        strict.remoteCommandLifetime = 60
        XCTAssertTrue(strict.isFresh(envelope(.remoteCommand(.start)), at: now(59)))
        XCTAssertNotEqual(strict, WatchFreshnessPolicy())
    }

    /// The safe way to fail: nothing is fresh under a lifetime that makes no sense, or at a time that is not one.
    func testNonsenseLifetimesAndTimesMakeNothingFresh() {
        let sent = envelope(.remoteCommand(.start))
        XCTAssertFalse(WatchFreshnessPolicy(remoteCommandLifetime: -1).isFresh(sent, at: now(0)))
        XCTAssertFalse(WatchFreshnessPolicy(remoteCommandLifetime: .nan).isFresh(sent, at: now(0)))
        XCTAssertTrue(WatchFreshnessPolicy(remoteCommandLifetime: 0).isFresh(sent, at: now(0)))
        XCTAssertFalse(WatchFreshnessPolicy(remoteCommandLifetime: 0).isFresh(sent, at: now(0.25)))

        let timeless = WatchEnvelope(id: Fixtures.id, sentAt: Date(timeIntervalSinceReferenceDate: .nan), message: .remoteCommand(.start))
        XCTAssertFalse(policy.isFresh(timeless, at: now(0)))
        XCTAssertFalse(policy.isFresh(sent, at: Date(timeIntervalSinceReferenceDate: .nan)))
        XCTAssertFalse(policy.isFresh(sent, at: Date(timeIntervalSinceReferenceDate: .infinity)))
    }
}
