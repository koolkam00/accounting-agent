import Analytics
import Core
import XCTest

/// Long seeded runs of everything that can happen to the log file, compared byte for byte after every step
/// with `ReferenceLogFile`, a restatement of the documented rules that touches no file and none of the
/// package's code. Each run works in its own scratch folder and removes it.
final class LogFileModelTests: XCTestCase {
    /// Text that can land in the file from outside and is never a record.
    private static let foreignText: [String] = [
        "# not a record",
        "{\"at\":\"2026",
        "{}",
        "{\"name\":\"app_opened\"}",
        "{\"at\":\"2026-11-29T14:02:11Z\",\"name\":\"from_a_newer_version\"}",
        "plain text with spaces",
        "caf\u{E9} \u{1F3C3}",
        "\n\n",
        String(repeating: "x", count: 700),
    ]

    private struct Tally {
        var records = 0
        var trims = 0
        var unreadableSeen = 0
    }

    func testTheFileAlwaysHoldsExactlyWhatTheWrittenRulesSay() throws {
        var total = Tally()
        for seed in 1...12 {
            let tally = try run(seed: UInt64(seed), steps: 400)
            total.records += tally.records
            total.trims += tally.trims
            total.unreadableSeen += tally.unreadableSeen
        }
        // The runs went where the rules matter.
        XCTAssertGreaterThan(total.records, 3_000)
        XCTAssertGreaterThan(total.trims, 40, "the size limit was crossed many times")
        XCTAssertGreaterThan(total.unreadableSeen, 500, "unreadable lines were present in many of the checks")
    }

    /// "The file is trimmed to its newest lines whenever an append takes it past this size": an append that
    /// lands exactly on the limit is not past it; one byte more is.
    func testAnAppendLandingExactlyOnTheLimitDoesNotTrimAndOneByteMoreDoes() throws {
        let line = ReferenceLog.line(.appOpened, at: Int(Fixture.instant.timeIntervalSince1970))
        for extra in [0, 1] {
            let temp = try TemporaryDirectory()
            defer { temp.remove() }
            let url = temp.file("events.jsonl")
            // Lines that are not records fill the file so that the new record's newline is byte 1024 + extra.
            let target = 1_024 + extra - (line.utf8.count + 1)
            var filler = ""
            while filler.utf8.count + 200 <= target {
                filler += String(repeating: "x", count: 99) + "\n"
            }
            filler += String(repeating: "y", count: target - filler.utf8.count - 1) + "\n"
            XCTAssertEqual(filler.utf8.count, target)
            try Data(filler.utf8).write(to: url)

            let sink = Fixture.sink(at: url, maximumFileBytes: 1_024)
            sink.record(.appOpened)
            XCTAssertEqual(sink.fileWriteFailureCount, 0)
            var model = ReferenceLogFile(maximumBytes: 1_024)
            model.appendForeign(Array(filler.utf8))
            model.append(line: line)
            XCTAssertEqual(try sink.storedText(), String(decoding: model.bytes ?? [], as: UTF8.self))
            if extra == 0 {
                XCTAssertEqual(try fileSize(url), 1_024, "exactly at the limit")
                XCTAssertEqual(try sink.storedText(), filler + line + "\n", "nothing was dropped")
                XCTAssertEqual(model.trimCount, 0)
            } else {
                XCTAssertLessThanOrEqual(try fileSize(url), 512, "one byte past the limit: cut to half of it")
                XCTAssertTrue(try sink.storedText().hasSuffix("y\n" + line + "\n"), "the newest lines are the ones kept")
                XCTAssertTrue(try sink.storedText().hasPrefix("x"), "whole lines only, oldest dropped first")
                XCTAssertEqual(model.trimCount, 1)
            }
        }
    }

    private func run(seed: UInt64, steps: Int) throws -> Tally {
        var random = TestRandom(seed: seed)
        let maximum = random.pick([1_024, 1_200, 1_500, 2_048])
        let capacity = random.pick([1, 3, 8, 50])
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let url = temp.file("events.jsonl")

        var now = 1_700_000_000 + random.below(100_000_000)
        let clock = ManualDateProvider(Date(timeIntervalSince1970: TimeInterval(now)))
        var sink = LocalAnalyticsSink(capacity: capacity, fileURL: url, maximumFileBytes: maximum, clock: clock)
        var model = ReferenceLogFile(maximumBytes: maximum)
        var ring: [AnalyticsRecord] = []
        var written: [String: AnalyticsRecord] = [:]      // every line the rules say was written → its record
        var tally = Tally()
        let events = AnalyticsEvent.allCases

        for step in 0..<steps {
            let pause = random.below(4)
            clock.advance(by: TimeInterval(pause))
            now += pause
            var what = "record"
            switch random.below(60) {
            case 0:
                what = "clear"
                try sink.clear()
                model.clear()
                ring = []
            case 1:
                what = "file removed from outside"
                if fileExists(url) { try FileManager.default.removeItem(at: url) }
                model.clear()
            case 2, 3:
                what = "new sink on the same file"
                sink = LocalAnalyticsSink(capacity: capacity, fileURL: url, maximumFileBytes: maximum, clock: clock)
                ring = []
            case 4, 5, 6:
                what = "foreign text"
                var raw = Array(random.pick(Self.foreignText).utf8)
                if random.below(2) == 0 { raw.append(0x0A) }
                model.appendForeign(raw)
                try overwrite(url, with: model.bytes)
            case 7, 8:
                what = "cut short"
                let count = random.within(1...40)
                if model.bytes != nil {
                    model.cutOff(last: count)
                    try overwrite(url, with: model.bytes)
                }
            default:
                let event = random.pick(events)
                sink.record(event)
                let line = ReferenceLog.line(event, at: now)
                let record = AnalyticsRecord(event: event, recordedAt: Date(timeIntervalSince1970: TimeInterval(now)))
                written[line] = record
                model.append(line: line)
                ring = Array((ring + [record]).suffix(capacity))
                tally.records += 1
                XCTAssertLessThanOrEqual(model.bytes?.count ?? 0, maximum, "seed \(seed) step \(step): the rules keep the file within its limit")
            }

            // The file, byte for byte.
            let context = "seed \(seed) step \(step) (\(what))"
            let onDisk: [UInt8]? = fileExists(url) ? Array(try Data(contentsOf: url)) : nil
            guard onDisk == model.bytes else {
                XCTFail("\(context): the file is\n\(describe(onDisk))\nbut the rules say\n\(describe(model.bytes))")
                return tally
            }
            // What the sink reports about it.
            let lines = model.lines.map { String(decoding: $0, as: UTF8.self) }
            let readable = lines.compactMap { written[$0] }
            let log = try sink.storedLog()
            XCTAssertEqual(log.records, readable, context)
            XCTAssertEqual(log.unreadableLineCount, lines.count - readable.count, context)
            XCTAssertEqual(try sink.storedText(), String(decoding: model.bytes ?? [], as: UTF8.self), context)
            XCTAssertEqual(sink.recentRecords(), ring, context)
            XCTAssertEqual(sink.fileWriteFailureCount, 0, context)
            XCTAssertEqual(temp.listing(), model.bytes == nil ? [] : ["events.jsonl"], context)
            if log.unreadableLineCount > 0 { tally.unreadableSeen += 1 }
        }
        tally.trims = model.trimCount
        return tally
    }

    /// Puts exactly these bytes at `url`, as something outside the sink would.
    private func overwrite(_ url: URL, with bytes: [UInt8]?) throws {
        try Data(bytes ?? []).write(to: url)
    }

    private func describe(_ bytes: [UInt8]?) -> String {
        guard let bytes else { return "(no file)" }
        return "\(bytes.count) bytes: " + String(decoding: bytes.suffix(400), as: UTF8.self).debugDescription
    }
}
