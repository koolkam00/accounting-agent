import Analytics
import Core
import XCTest

/// The optional local JSON-lines file: written on record, read back for the runner, removed on clear.
/// Every test works in its own scratch folder and removes it.
final class LocalAnalyticsSinkFileTests: XCTestCase {
    // MARK: Write and read back

    func testEventsAreWrittenAsJSONLinesAndReadBackInOrder() throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let clock = Fixture.clock()
        let sink = Fixture.sink(at: temp.file("events.jsonl"), clock: clock)
        let events = Fixture.events(0..<30)
        for event in events {
            sink.record(event)
            clock.advance(by: 2)
        }

        let log = try sink.storedLog()
        XCTAssertEqual(log.unreadableLineCount, 0)
        XCTAssertEqual(log.records.map(\.event), events)
        XCTAssertEqual(log.records.map(\.recordedAt), (0..<30).map { Fixture.instant.addingTimeInterval(Double($0) * 2) })
        XCTAssertEqual(log.records, sink.recentRecords(), "memory and disk agree")
        XCTAssertEqual(sink.fileWriteFailureCount, 0)

        let lines = try sink.storedText().split(separator: "\n", omittingEmptySubsequences: false)
        XCTAssertEqual(lines.count, 31, "30 lines, each ended by a newline")
        XCTAssertEqual(lines.last, "")
        for line in lines.dropLast() {
            let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])
            XCTAssertNotNil(object["name"] as? String)
            XCTAssertNotNil(object["at"] as? String)
        }
    }

    func testFileFormatIsPinned() throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let clock = Fixture.clock()
        let sink = Fixture.sink(at: temp.file("events.jsonl"), clock: clock)
        sink.record(.appOpened)
        clock.advance(by: 49)
        sink.record(.captureStarted(view: .side, environment: .treadmill))
        clock.advance(by: 60)
        sink.record(.analysisCompleted(durationBucket: .from15To30Seconds))
        sink.record(.metricDetailOpened(.groundContactTime))
        sink.record(.resultViewed(detailed: false))

        let expected = """
        {"at":"2026-11-29T14:02:11Z","name":"app_opened"}
        {"at":"2026-11-29T14:03:00Z","environment":"treadmill","name":"capture_started","view":"side"}
        {"at":"2026-11-29T14:04:00Z","durationBucket":"15to30s","name":"analysis_completed"}
        {"at":"2026-11-29T14:04:00Z","metric":"S8","name":"metric_detail_opened"}
        {"at":"2026-11-29T14:04:00Z","detailed":false,"name":"result_viewed"}

        """
        XCTAssertEqual(try sink.storedText(), expected)
        XCTAssertEqual(try String(contentsOf: temp.file("events.jsonl"), encoding: .utf8), expected, "storedText is the file itself")
    }

    /// Contract C3: "Events carry no free text, no metric values, no identifiers beyond an event name + small enums."
    /// With every possible event written, each line is a date-time, a name, and at most two tokens or flags.
    func testTheFileHoldsOnlyDateTimesNamesAndClosedSetTokens() throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let sink = Fixture.sink(at: temp.file("events.jsonl"), capacity: 500)
        sink.record(contentsOf: AnalyticsEvent.allCases)

        let lines = try sink.storedText().split(separator: "\n")
        XCTAssertEqual(lines.count, AnalyticsEvent.allCases.count)
        let tokenOrFlag = #"("[A-Za-z0-9.]+"|true|false)"#
        let shape = #"^\{"at":"\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z"(,"[A-Za-z]+":"# + tokenOrFlag + #"){0,2},"name":"[a-z_]+"(,"[A-Za-z]+":"# + tokenOrFlag + #"){0,2}\}$"#
        for line in lines {
            XCTAssertNotNil(line.range(of: shape, options: .regularExpression), String(line))
            XCTAssertLessThanOrEqual(line.split(separator: ",").count, 4, String(line))
        }
        XCTAssertEqual(try sink.storedLog().records.map(\.event), AnalyticsEvent.allCases)
    }

    func testNothingIsCreatedUntilTheFirstEventAndMissingFoldersAreMade() throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let url = temp.url.appendingPathComponent("Analytics/Local/events.jsonl", isDirectory: false)
        let sink = Fixture.sink(at: url)
        XCTAssertEqual(sink.fileURL, url)
        XCTAssertEqual(temp.listing(), [], "creating a sink writes nothing")
        XCTAssertEqual(try sink.storedLog(), .empty, "reading with no file is an empty log, not an error")
        XCTAssertEqual(try sink.storedText(), "")
        XCTAssertEqual(temp.listing(), [], "reading writes nothing")

        sink.record(.onboardingCompleted)
        XCTAssertEqual(temp.listing(), ["Analytics", "Analytics/Local", "Analytics/Local/events.jsonl"])
        XCTAssertEqual(try sink.storedLog().records.map(\.event), [.onboardingCompleted])
    }

    func testANewSinkContinuesTheSameFileButStartsWithAnEmptyRing() throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let url = temp.file("events.jsonl")
        let first = Fixture.sink(at: url)
        first.record(contentsOf: [.appOpened, .captureCompleted])

        let second = Fixture.sink(at: url, clock: ManualDateProvider(Fixture.instant.addingTimeInterval(86_400)))
        XCTAssertEqual(second.recentRecords(), [], "the ring is this run of the app only")
        second.record(.driftViewed)

        XCTAssertEqual(try second.storedLog().records.map(\.event), [.appOpened, .captureCompleted, .driftViewed])
        XCTAssertEqual(try first.storedLog(), try second.storedLog())
        XCTAssertEqual(second.recentRecords().map(\.event), [.driftViewed])
    }

    func testOnlyTheLogFileIsEverLeftInItsFolder() throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let sink = Fixture.sink(at: temp.file("events.jsonl"), maximumFileBytes: 1024)
        sink.record(contentsOf: Fixture.events(0..<200))   // crosses the size limit many times
        _ = try sink.storedLog()
        XCTAssertEqual(temp.listing(), ["events.jsonl"], "no scratch files from rewriting")
    }

    // MARK: Clear

    func testClearRemovesTheFileAndEmptiesMemoryAndRecordingStartsAFreshFile() throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let url = temp.file("events.jsonl")
        let sink = Fixture.sink(at: url)
        sink.record(contentsOf: Fixture.events(0..<12))
        XCTAssertTrue(fileExists(url))

        try sink.clear()
        XCTAssertFalse(fileExists(url), "the file is gone, not emptied")
        XCTAssertEqual(temp.listing(), [])
        XCTAssertEqual(sink.recentRecords(), [])
        XCTAssertEqual(try sink.storedLog(), .empty)
        XCTAssertEqual(try sink.storedText(), "")

        sink.record(.deleteAllCompleted)
        XCTAssertEqual(try sink.storedLog().records.map(\.event), [.deleteAllCompleted])
        XCTAssertEqual(sink.recentRecords().map(\.event), [.deleteAllCompleted])
    }

    func testClearWithNoFileIsNotAnErrorAndCanBeRepeated() throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let sink = Fixture.sink(at: temp.file("events.jsonl"))
        XCTAssertNoThrow(try sink.clear())
        sink.record(.appOpened)
        XCTAssertNoThrow(try sink.clear())
        XCTAssertNoThrow(try sink.clear())
        XCTAssertEqual(temp.listing(), [])
    }

    func testClearAlsoRemovesWhatAnEarlierRunWrote() throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let url = temp.file("events.jsonl")
        Fixture.sink(at: url).record(contentsOf: Fixture.events(0..<5))
        let later = Fixture.sink(at: url)
        try later.clear()
        XCTAssertFalse(fileExists(url))
    }

    func testAFileRemovedFromOutsideIsSimplyStartedAgain() throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let url = temp.file("events.jsonl")
        let sink = Fixture.sink(at: url)
        sink.record(.appOpened)
        try FileManager.default.removeItem(at: url)   // e.g. "delete everything" removed the folder's contents
        XCTAssertEqual(try sink.storedLog(), .empty)
        sink.record(.captureCompleted)
        XCTAssertEqual(try sink.storedLog().records.map(\.event), [.captureCompleted])
        XCTAssertEqual(sink.fileWriteFailureCount, 0)
    }

    // MARK: Damaged or foreign content

    func testLinesThatCannotBeReadAreSkippedAndCounted() throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let url = temp.file("events.jsonl")
        let existing = """
        {"at":"2026-11-28T09:00:00Z","name":"app_opened"}
        {"at":"2026-11-28T09:00:05Z","name":"event_from_a_newer_version","detail":"x"}
        this is not json

        {"at":"2026-11-28T09:00:09Z","name":"metric_detail_opened","metric":"S7.ratio"}

        """
        try Data(existing.utf8).write(to: url)
        let sink = Fixture.sink(at: url)
        sink.record(.exportRequested)

        let log = try sink.storedLog()
        XCTAssertEqual(log.records.map(\.event), [.appOpened, .metricDetailOpened(.verticalRatio), .exportRequested])
        XCTAssertEqual(log.unreadableLineCount, 2, "blank lines are not counted")
        XCTAssertFalse(log.isEmpty)
        XCTAssertTrue(try sink.storedText().hasPrefix(existing), "existing lines are left as they were")
    }

    /// "A last line cut short (the app was stopped mid-write) must not swallow the new record."
    func testALastLineCutShortDoesNotSwallowTheNextRecord() throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let url = temp.file("events.jsonl")
        try Data(#"{"at":"2026-11-28T09:00:00Z","name":"app_opened"}"#.utf8).write(to: url)   // no newline at the end
        let whole = Fixture.sink(at: url)
        whole.record(.captureCompleted)
        XCTAssertEqual(try whole.storedLog(), AnalyticsStoredLog(records: [
            AnalyticsRecord(event: .appOpened, recordedAt: Date(timeIntervalSince1970: 1_795_856_400)),
            AnalyticsRecord(event: .captureCompleted, recordedAt: Fixture.instant),
        ]))

        try Data(#"{"at":"2026-11-28T09:00:00Z","name":"app_op"#.utf8).write(to: url)   // cut mid-record
        let torn = Fixture.sink(at: url)
        torn.record(.captureCompleted)
        torn.record(.driftViewed)
        let log = try torn.storedLog()
        XCTAssertEqual(log.records.map(\.event), [.captureCompleted, .driftViewed])
        XCTAssertEqual(log.unreadableLineCount, 1)
    }
}
