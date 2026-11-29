import Analytics
import Core
import XCTest

/// Things the local log must never do, and odd files it must cope with.
/// Every test works in its own scratch folder and removes it.
final class LocalLogSafetyTests: XCTestCase {
    private func isLink(_ url: URL) -> Bool {
        (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) != nil
    }

    private func assertRefused(_ sink: LocalAnalyticsSink, _ message: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try sink.storedLog(), message, file: file, line: line) { XCTAssertEqual($0 as? AnalyticsLogError, .notAFile, file: file, line: line) }
        XCTAssertThrowsError(try sink.storedText(), message, file: file, line: line) { XCTAssertEqual($0 as? AnalyticsLogError, .notAFile, file: file, line: line) }
        XCTAssertThrowsError(try sink.clear(), message, file: file, line: line) { XCTAssertEqual($0 as? AnalyticsLogError, .notAFile, file: file, line: line) }
    }

    // MARK: Links

    /// "The log's URL names a folder or a symbolic link, not a plain file. Nothing is written into it or
    /// through it, read from it, or removed."
    func testALinkAtTheLogURLIsNeverWrittenThroughReadOrRemoved() throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let elsewhere = temp.file("elsewhere.jsonl")
        let original = #"{"at":"2026-11-28T09:00:00Z","name":"app_opened"}"# + "\n"
        try Data(original.utf8).write(to: elsewhere)
        let link = temp.file("events.jsonl")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: elsewhere)

        let sink = Fixture.sink(at: link, capacity: 100, maximumFileBytes: 1_024)
        sink.record(contentsOf: Fixture.events(0..<40))   // would cross the size limit, and so rewrite the file
        XCTAssertEqual(sink.fileWriteFailureCount, 40)
        XCTAssertEqual(sink.recentRecords().map(\.event), Fixture.events(0..<40), "still in memory")
        assertRefused(sink, "a link to a file")

        XCTAssertEqual(try String(contentsOf: elsewhere, encoding: .utf8), original, "nothing was written through the link")
        XCTAssertTrue(isLink(link), "the link was neither replaced by a file nor removed")
        XCTAssertEqual(temp.listing(), ["elsewhere.jsonl", "events.jsonl"])
    }

    func testALinkToAFolderOrToNothingIsRefusedToo() throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let folder = temp.url.appendingPathComponent("Folder", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: nil)
        try Data("kept".utf8).write(to: folder.appendingPathComponent("kept.txt", isDirectory: false))
        let toFolder = temp.file("to-folder")
        try FileManager.default.createSymbolicLink(at: toFolder, withDestinationURL: folder)
        let toNothing = temp.file("to-nothing")
        try FileManager.default.createSymbolicLink(at: toNothing, withDestinationURL: temp.file("missing.jsonl"))

        for link in [toFolder, toNothing] {
            let sink = Fixture.sink(at: link)
            sink.record(.appOpened)
            XCTAssertEqual(sink.fileWriteFailureCount, 1, link.lastPathComponent)
            assertRefused(sink, link.lastPathComponent)
            XCTAssertTrue(isLink(link), link.lastPathComponent)
        }
        XCTAssertEqual(temp.listing(), ["Folder", "Folder/kept.txt", "to-folder", "to-nothing"])
    }

    /// "(Links further up the path are fine.)" Temporary and container folders are often reached through one.
    func testALinkFurtherUpThePathIsFollowed() throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let folder = temp.url.appendingPathComponent("Real", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: nil)
        let alias = temp.url.appendingPathComponent("Alias", isDirectory: false)
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: folder)

        let sink = LocalAnalyticsSink(directory: alias, clock: Fixture.clock())
        sink.record(contentsOf: [.appOpened, .captureCompleted])
        XCTAssertEqual(sink.fileWriteFailureCount, 0)
        XCTAssertEqual(try sink.storedLog().records.map(\.event), [.appOpened, .captureCompleted])
        XCTAssertTrue(fileExists(folder.appendingPathComponent(LocalAnalyticsSink.defaultFileName, isDirectory: false)))
        try sink.clear()
        XCTAssertEqual(temp.listing(), ["Alias", "Real"])
    }

    // MARK: Odd content

    /// "The newest line is always kept", and a line that cannot fit goes at the first trim.
    func testAnOversizedForeignLineGoesAtTheFirstTrimAndTheNewRecordStays() throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let url = temp.file("events.jsonl")
        try Data(repeating: 0x41, count: 5_000).write(to: url)   // one long line, no newline at its end
        let sink = Fixture.sink(at: url, maximumFileBytes: 1_024)
        sink.record(.appOpened)
        XCTAssertEqual(sink.fileWriteFailureCount, 0)
        XCTAssertEqual(try sink.storedText(), ReferenceLog.line(.appOpened, at: Int(Fixture.instant.timeIntervalSince1970)) + "\n")
        XCTAssertEqual(try sink.storedLog(), AnalyticsStoredLog(records: [AnalyticsRecord(event: .appOpened, recordedAt: Fixture.instant)]))
    }

    func testAFileOfBytesThatAreNotTextIsReportedAsUnreadableLinesNotAsAnError() throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let url = temp.file("events.jsonl")
        try Data([0xFF, 0xFE, 0x0A, 0x00, 0x0A, 0xC3, 0x28, 0x0A]).write(to: url)
        let sink = Fixture.sink(at: url)
        let log = try sink.storedLog()
        XCTAssertEqual(log.records, [])
        XCTAssertEqual(log.unreadableLineCount, 3)
        XCTAssertFalse(log.isEmpty, "a file with only unreadable lines is not an empty log")
        XCTAssertEqual(try sink.storedText().filter { $0 == "\n" }.count, 3)
        XCTAssertEqual(sink.recentRecords(), [], "reading takes nothing into memory")
    }

    func testLinesEndedTheWindowsWayAreRead() throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let url = temp.file("events.jsonl")
        let first = ReferenceLog.line(.appOpened, at: 1_795_856_400)
        let second = ReferenceLog.line(.metricDetailOpened(.cadence), at: 1_795_856_460)
        try Data("\(first)\r\n\(second)\r\n".utf8).write(to: url)
        let sink = Fixture.sink(at: url)
        XCTAssertEqual(try sink.storedLog(), AnalyticsStoredLog(records: [
            AnalyticsRecord(event: .appOpened, recordedAt: Date(timeIntervalSince1970: 1_795_856_400)),
            AnalyticsRecord(event: .metricDetailOpened(.cadence), recordedAt: Date(timeIntervalSince1970: 1_795_856_460)),
        ]))
    }

    /// "Anything that is not a file URL is ignored (memory only)", also when it is given as the folder.
    func testAFolderThatIsNotOnThisDeviceMeansMemoryOnly() throws {
        let remote = try XCTUnwrap(URL(string: "formline-test://example.invalid/Analytics/"))
        XCTAssertFalse(remote.isFileURL)
        let sink = LocalAnalyticsSink(directory: remote, clock: Fixture.clock())
        XCTAssertNil(sink.fileURL)
        sink.record(.appOpened)
        XCTAssertEqual(sink.fileWriteFailureCount, 0)
        XCTAssertEqual(try sink.storedLog(), .empty)
        XCTAssertEqual(sink.recentRecords().map(\.event), [.appOpened])
    }

    // MARK: Delete everything

    /// "With a `LocalAnalyticsSink`, note this before calling its `clear()`, or not at all: noted afterwards
    /// it starts a new log file, and 'delete everything' would leave that file behind."
    func testDeleteEverythingLeavesNothingOnlyWhenClearIsTheLastStep() throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let sink = Fixture.sink(at: temp.file("events.jsonl"))
        sink.record(contentsOf: Fixture.events(0..<9))

        sink.record(.deleteAllCompleted)
        try sink.clear()
        XCTAssertEqual(temp.listing(), [], "noted first, cleared last: nothing is left on disk")
        XCTAssertEqual(sink.recentRecords(), [], "and nothing in memory")

        try sink.clear()
        sink.record(.deleteAllCompleted)
        XCTAssertEqual(temp.listing(), ["events.jsonl"], "noted after the clear, the event starts a new file")
        XCTAssertEqual(try sink.storedLog().records.map(\.event), [.deleteAllCompleted])
    }

    // MARK: Nothing but the events

    /// The file is a function of the events and the seconds they were noted at, and of nothing else: not of
    /// where it is kept, how large the ring is, which sink wrote it, or how many sinks came before.
    func testTheFileHoldsNothingBeyondTheEventsAndTheirTimes() throws {
        let events = Fixture.events(0..<120)
        var texts: [String] = []
        for (capacity, folderName) in [(1, "Zq9"), (500, "Some Other Folder")] {
            let temp = try TemporaryDirectory()
            defer { temp.remove() }
            let clock = Fixture.clock()
            let folder = temp.url.appendingPathComponent(folderName, isDirectory: true)
            var sink = LocalAnalyticsSink(capacity: capacity, directory: folder, clock: clock)
            for (index, event) in events.enumerated() {
                if capacity == 1, index % 25 == 24 {
                    sink = LocalAnalyticsSink(capacity: capacity, directory: folder, clock: clock)   // a later run of the app
                }
                sink.record(event)
                clock.advance(by: 3)
            }
            let text = try sink.storedText()
            XCTAssertFalse(text.contains(temp.url.lastPathComponent), "the scratch folder's name is in the log")
            XCTAssertFalse(text.contains(folderName))
            texts.append(text)
        }
        let start = Int(Fixture.instant.timeIntervalSince1970)
        let expected = events.enumerated().map { ReferenceLog.line($0.element, at: start + 3 * $0.offset) + "\n" }.joined()
        XCTAssertEqual(texts, [expected, expected])
    }

    // MARK: Many threads

    /// Recording, reading and clearing from many threads at once: every line stays whole, and memory and disk
    /// end up telling the same story. (Run under the thread sanitizer, this is also the data-race check.)
    func testMixedUseFromManyThreadsKeepsTheLogWhole() throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let sink = Fixture.sink(at: temp.file("events.jsonl"), capacity: 2_000)
        let events = AnalyticsEvent.allCases
        DispatchQueue.concurrentPerform(iterations: 800) { index in
            switch index % 8 {
            case 0: _ = sink.recentRecords()
            case 1: _ = try? sink.storedLog()
            case 2: _ = try? sink.storedText()
            case 3: _ = sink.fileWriteFailureCount
            case 4 where index % 160 == 4: try? sink.clear()
            default: sink.record(events[index % events.count])
            }
        }
        let log = try sink.storedLog()
        XCTAssertEqual(log.unreadableLineCount, 0)
        XCTAssertEqual(log.records, sink.recentRecords(), "a clear empties both, so they always hold the same records")
        XCTAssertEqual(sink.fileWriteFailureCount, 0)
        XCTAssertEqual(temp.listing(), log.records.isEmpty ? [] : ["events.jsonl"])
    }
}
