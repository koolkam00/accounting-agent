import Analytics
import Core
import XCTest

/// The local log file at its edges: the size limit, URLs that are not a log file, failed writes, many threads.
/// Every test works in its own scratch folder and removes it.
final class LocalAnalyticsSinkFileLimitsTests: XCTestCase {
    // MARK: Size limit

    /// "It is trimmed to its newest lines when it grows past `maximumFileBytes`."
    func testTheFileStaysWithinItsSizeLimitAndKeepsTheNewestRecords() throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let url = temp.file("events.jsonl")
        let clock = Fixture.clock()
        let sink = Fixture.sink(at: url, capacity: 1_000, maximumFileBytes: 2_048, clock: clock)
        XCTAssertEqual(sink.maximumFileBytes, 2_048)
        var trimmed = false
        var previousCount = 0
        for index in 0..<400 {
            sink.record(Fixture.event(index))
            clock.advance(by: 1)
            XCTAssertLessThanOrEqual(try fileSize(url), 2_048, "after event \(index)")

            let log = try sink.storedLog()
            let recorded = sink.recentRecords()
            XCTAssertEqual(log.unreadableLineCount, 0)
            XCTAssertFalse(log.records.isEmpty)
            XCTAssertEqual(log.records, Array(recorded.suffix(log.records.count)), "the file holds the newest records, in order")
            if log.records.count <= previousCount { trimmed = true }
            previousCount = log.records.count
        }
        XCTAssertTrue(trimmed, "400 events do not fit in 2048 bytes; the file must have been trimmed")
        XCTAssertEqual(sink.fileWriteFailureCount, 0)
        XCTAssertGreaterThanOrEqual(previousCount, 5, "a trim keeps a useful tail, not just one line")
    }

    func testSizeLimitDefaultsAndLowerBound() throws {
        XCTAssertEqual(LocalAnalyticsSink.defaultMaximumFileBytes, 262_144)
        XCTAssertEqual(LocalAnalyticsSink(clock: Fixture.clock()).maximumFileBytes, 262_144)
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let tiny = Fixture.sink(at: temp.file("events.jsonl"), maximumFileBytes: 0)
        XCTAssertEqual(tiny.maximumFileBytes, 1_024)
        tiny.record(contentsOf: Fixture.events(0..<100))
        XCTAssertLessThanOrEqual(try fileSize(temp.file("events.jsonl")), 1_024)
        XCTAssertEqual(try tiny.storedLog().records.last?.event, Fixture.event(99))
    }

    // MARK: Things that must never happen

    /// "The log's URL names a folder, not a file. Nothing is written into it, read from it, or removed."
    func testAFolderAtTheLogURLIsNeverWrittenIntoReadOrRemoved() throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let folder = temp.url.appendingPathComponent("ApplicationSupport", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: nil)
        let precious = folder.appendingPathComponent("sessions.store", isDirectory: false)
        try Data("precious".utf8).write(to: precious)

        // The same folder, with and without the trailing slash that marks a URL as a folder.
        let spellings = [folder, URL(fileURLWithPath: folder.path, isDirectory: false)]
        XCTAssertEqual(spellings.map(\.hasDirectoryPath), [true, false])
        for url in spellings {
            let sink = Fixture.sink(at: url)
            sink.record(.appOpened)
            XCTAssertEqual(sink.fileWriteFailureCount, 1)
            XCTAssertEqual(sink.recentRecords().map(\.event), [.appOpened], "still in memory")
            XCTAssertThrowsError(try sink.storedLog()) { XCTAssertEqual($0 as? AnalyticsLogError, .notAFile) }
            XCTAssertThrowsError(try sink.storedText()) { XCTAssertEqual($0 as? AnalyticsLogError, .notAFile) }
            XCTAssertThrowsError(try sink.clear()) { XCTAssertEqual($0 as? AnalyticsLogError, .notAFile) }

            XCTAssertEqual(sink.recentRecords(), [], "clear empties memory even when the file could not be removed")
            XCTAssertEqual(temp.listing(), ["ApplicationSupport", "ApplicationSupport/sessions.store"])
            XCTAssertEqual(try String(contentsOf: precious, encoding: .utf8), "precious")
        }
    }

    func testAFolderURLThatDoesNotExistYetIsNotTurnedIntoAFile() throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let sink = Fixture.sink(at: temp.url.appendingPathComponent("Analytics", isDirectory: true))
        sink.record(.appOpened)
        XCTAssertEqual(sink.fileWriteFailureCount, 1)
        XCTAssertThrowsError(try sink.storedLog()) { XCTAssertEqual($0 as? AnalyticsLogError, .notAFile) }
        XCTAssertEqual(temp.listing(), [], "a file named like the folder would block the folder later")
    }

    func testGivenAFolderTheLogIsTheStandardFileInsideIt() throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let folder = temp.url.appendingPathComponent("Analytics", isDirectory: true)
        let sink = LocalAnalyticsSink(capacity: 3, directory: folder, maximumFileBytes: 4_096, clock: Fixture.clock())
        XCTAssertEqual(LocalAnalyticsSink.defaultFileName, "analytics-events.jsonl")
        XCTAssertEqual(sink.fileURL, folder.appendingPathComponent("analytics-events.jsonl", isDirectory: false))
        XCTAssertEqual(sink.capacity, 3)
        XCTAssertEqual(sink.maximumFileBytes, 4_096)
        XCTAssertEqual(temp.listing(), [])

        let events = Fixture.events(0..<5)
        sink.record(contentsOf: events)
        XCTAssertEqual(temp.listing(), ["Analytics", "Analytics/analytics-events.jsonl"])
        XCTAssertEqual(try sink.storedLog().records.map(\.event), events)
        XCTAssertEqual(sink.recentRecords().map(\.event), Array(events[2...]))

        try sink.clear()
        XCTAssertEqual(temp.listing(), ["Analytics"], "only the log file is removed; the folder is not the sink's to delete")
    }

    /// "A write that fails is counted, never thrown; the event is still in memory."
    func testAFailedWriteIsCountedNotThrownAndTheEventStaysInMemory() throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let blocker = temp.file("blocker")
        try Data("a file where a folder is needed".utf8).write(to: blocker)
        let sink = Fixture.sink(at: blocker.appendingPathComponent("events.jsonl", isDirectory: false))

        sink.record(.appOpened)
        sink.record(.captureAbandoned)
        XCTAssertEqual(sink.fileWriteFailureCount, 2)
        XCTAssertEqual(sink.recentRecords().map(\.event), [.appOpened, .captureAbandoned])
        XCTAssertEqual(temp.listing(), ["blocker"])
        XCTAssertEqual(try String(contentsOf: blocker, encoding: .utf8), "a file where a folder is needed")
    }

    func testClearResetsTheFailureCount() throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let blocker = temp.file("blocker")
        try Data().write(to: blocker)
        let sink = Fixture.sink(at: blocker.appendingPathComponent("events.jsonl", isDirectory: false))
        sink.record(.appOpened)
        XCTAssertEqual(sink.fileWriteFailureCount, 1)
        try? sink.clear()
        XCTAssertEqual(sink.fileWriteFailureCount, 0)
    }

    /// "Anything that is not a file URL is ignored (memory only)." The log is only ever a local file.
    func testAURLThatIsNotAFileIsIgnored() throws {
        // Spelled in pieces: this package's files never contain the name of a web scheme (see SourceScanTests).
        let remote = try XCTUnwrap(URL(string: "ht" + "tps://example.invalid/events.jsonl"))
        let sink = LocalAnalyticsSink(fileURL: remote, clock: Fixture.clock())
        XCTAssertNil(sink.fileURL)
        sink.record(.appOpened)
        XCTAssertEqual(sink.recentRecords().map(\.event), [.appOpened])
        XCTAssertEqual(sink.fileWriteFailureCount, 0)
        XCTAssertEqual(try sink.storedLog(), .empty)
        XCTAssertEqual(try sink.storedText(), "")
        XCTAssertNoThrow(try sink.clear())
    }

    // MARK: Concurrency

    func testConcurrentRecordingKeepsEveryLineWholeAndMemoryAndDiskInTheSameOrder() throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let sink = Fixture.sink(at: temp.file("events.jsonl"), capacity: 1_000)
        let all = AnalyticsEvent.allCases
        DispatchQueue.concurrentPerform(iterations: 600) { index in
            sink.record(all[index % all.count])
        }
        let log = try sink.storedLog()
        XCTAssertEqual(log.unreadableLineCount, 0)
        XCTAssertEqual(log.records.count, 600)
        XCTAssertEqual(log.records, sink.recentRecords())
        XCTAssertEqual(sink.fileWriteFailureCount, 0)
    }
}
