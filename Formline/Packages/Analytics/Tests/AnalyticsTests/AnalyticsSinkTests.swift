import Analytics
import Core
import XCTest

/// The protocol, the no-op default, and the in-memory ring of `LocalAnalyticsSink`.
final class AnalyticsSinkTests: XCTestCase {
    // MARK: No-op

    /// Contract C3: "default sink is `NoOpAnalyticsSink`".
    func testNoOpSinkHasNowhereToKeepAnything() {
        let sink = NoOpAnalyticsSink()
        for event in AnalyticsEvent.allCases {
            sink.record(event)
        }
        XCTAssertEqual(MemoryLayout<NoOpAnalyticsSink>.size, 0, "a type with no storage cannot keep an event")
    }

    func testTheDefaultSinkIsReachableAsNoOp() {
        func takesASink(_ sink: some AnalyticsSink) -> String { "\(type(of: sink))" }
        XCTAssertEqual(takesASink(.noOp), "NoOpAnalyticsSink")
        let erased: any AnalyticsSink = NoOpAnalyticsSink.noOp
        erased.record(.appOpened)
        XCTAssertTrue(erased is NoOpAnalyticsSink)
    }

    func testSinksAreInterchangeableBehindTheProtocol() {
        let local = LocalAnalyticsSink(capacity: 4, clock: Fixture.clock())
        let sinks: [any AnalyticsSink] = [NoOpAnalyticsSink(), local]
        for sink in sinks {
            sink.record(.appOpened)
            sink.record(contentsOf: [.captureCompleted, .driftViewed])
        }
        XCTAssertEqual(local.recentRecords().map(\.event), [.appOpened, .captureCompleted, .driftViewed])
    }

    func testRecordContentsOfKeepsTheOrderOfARefusalsReasons() {
        let sink = LocalAnalyticsSink(clock: Fixture.clock())
        sink.record(contentsOf: AnalyticsEvent.refusals(for: AnalysisRefusal(reasons: [.clipTooShort, .heightMissing])))
        XCTAssertEqual(sink.recentRecords().map(\.event), [.analysisRefused(.clipTooShort), .analysisRefused(.heightMissing)])
    }

    // MARK: Ring bound and ordering

    /// "a bounded in-memory ring": the newest `capacity` events, oldest first.
    func testRingKeepsOnlyTheNewestCapacityEventsOldestFirst() {
        let clock = Fixture.clock()
        let sink = LocalAnalyticsSink(capacity: 5, clock: clock)
        let events = Fixture.events(0..<13)
        for event in events {
            sink.record(event)
            clock.advance(by: 1)
        }
        let records = sink.recentRecords()
        XCTAssertEqual(records.count, 5)
        XCTAssertEqual(records.map(\.event), Array(events[8...]))
        XCTAssertEqual(records.map(\.recordedAt), (8..<13).map { Fixture.instant.addingTimeInterval(Double($0)) })
    }

    func testRingIsNeverLargerThanItsCapacityWhileRecording() {
        let sink = LocalAnalyticsSink(capacity: 3, clock: Fixture.clock())
        let events = Fixture.events(0..<40)
        for (index, event) in events.enumerated() {
            sink.record(event)
            let kept = sink.recentRecords().map(\.event)
            XCTAssertLessThanOrEqual(kept.count, 3)
            XCTAssertEqual(kept, Array(events[max(0, index - 2)...index]))
        }
    }

    func testBelowCapacityEverythingIsKeptInRecordingOrder() {
        let sink = LocalAnalyticsSink(capacity: 100, clock: Fixture.clock())
        let events = Fixture.events(0..<AnalyticsEvent.allCases.count)
        sink.record(contentsOf: events)
        XCTAssertEqual(sink.recentRecords().map(\.event), events)
        XCTAssertEqual(Set(sink.recentRecords().map(\.recordedAt)), [Fixture.instant])
    }

    func testTheSameEventTwiceIsKeptTwice() {
        let sink = LocalAnalyticsSink(capacity: 10, clock: Fixture.clock())
        sink.record(.drillOpened)
        sink.record(.drillOpened)
        XCTAssertEqual(sink.recentRecords().map(\.event), [.drillOpened, .drillOpened])
    }

    func testCapacityDefaultsAndLowerBound() {
        XCTAssertEqual(LocalAnalyticsSink.defaultCapacity, 200)
        XCTAssertEqual(LocalAnalyticsSink(clock: Fixture.clock()).capacity, 200)
        XCTAssertEqual(LocalAnalyticsSink(capacity: 0, clock: Fixture.clock()).capacity, 1)
        XCTAssertEqual(LocalAnalyticsSink(capacity: -7, clock: Fixture.clock()).capacity, 1)

        let one = LocalAnalyticsSink(capacity: 0, clock: Fixture.clock())
        one.record(.appOpened)
        one.record(.exportRequested)
        XCTAssertEqual(one.recentRecords().map(\.event), [.exportRequested])
    }

    func testTheClockStampsEachRecordCutToTheWholeSecond() {
        let clock = ManualDateProvider(Fixture.instant.addingTimeInterval(0.75))
        let sink = LocalAnalyticsSink(clock: clock)
        sink.record(.appOpened)
        clock.advance(by: 61)
        sink.record(.captureCompleted)
        XCTAssertEqual(sink.recentRecords(), [
            AnalyticsRecord(event: .appOpened, recordedAt: Fixture.instant),
            AnalyticsRecord(event: .captureCompleted, recordedAt: Fixture.instant.addingTimeInterval(61)),
        ])
    }

    // MARK: Memory only

    func testWithoutAFileURLNothingIsStoredAndClearEmptiesTheRing() throws {
        let sink = LocalAnalyticsSink(capacity: 8, clock: Fixture.clock())
        XCTAssertNil(sink.fileURL)
        sink.record(contentsOf: Fixture.events(0..<5))
        XCTAssertEqual(try sink.storedLog(), .empty)
        XCTAssertTrue(try sink.storedLog().isEmpty)
        XCTAssertEqual(try sink.storedText(), "")
        XCTAssertEqual(sink.fileWriteFailureCount, 0)

        try sink.clear()
        XCTAssertEqual(sink.recentRecords(), [])
        sink.record(.appOpened)
        XCTAssertEqual(sink.recentRecords().map(\.event), [.appOpened], "usable after a clear")
    }

    func testConcurrentRecordingLosesNothingInMemory() {
        let sink = LocalAnalyticsSink(capacity: 2_000, clock: Fixture.clock())
        let all = AnalyticsEvent.allCases
        DispatchQueue.concurrentPerform(iterations: 1_000) { index in
            sink.record(all[index % all.count])
        }
        let recorded = sink.recentRecords().map(\.event)
        XCTAssertEqual(recorded.count, 1_000)
        var expected: [AnalyticsEvent: Int] = [:]
        for index in 0..<1_000 {
            expected[all[index % all.count], default: 0] += 1
        }
        var actual: [AnalyticsEvent: Int] = [:]
        for event in recorded {
            actual[event, default: 0] += 1
        }
        XCTAssertEqual(actual, expected)
    }
}
