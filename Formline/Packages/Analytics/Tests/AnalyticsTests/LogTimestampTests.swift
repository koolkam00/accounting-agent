import Analytics
import Core
import XCTest

/// The `at` of a log line, checked against a calendar worked out by integer arithmetic (`ReferenceLog`)
/// instead of against the formatter that wrote it.
final class LogTimestampTests: XCTestCase {
    private func writtenAt(_ record: AnalyticsRecord) throws -> String {
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: JSONEncoder().encode(record)) as? [String: Any])
        return try XCTUnwrap(object["at"] as? String)
    }

    private func decode(at text: String) throws -> AnalyticsRecord {
        try JSONDecoder().decode(AnalyticsRecord.self, from: Data(#"{"at":"\#(text)","name":"app_opened"}"#.utf8))
    }

    /// The hand-made calendar itself, pinned at instants whose date-time is common knowledge.
    func testTheHandMadeCalendarIsRightAtWellKnownInstants() {
        XCTAssertEqual(ReferenceLog.timestamp(0), "1970-01-01T00:00:00Z")
        XCTAssertEqual(ReferenceLog.timestamp(-1), "1969-12-31T23:59:59Z")
        XCTAssertEqual(ReferenceLog.timestamp(86_399), "1970-01-01T23:59:59Z")
        XCTAssertEqual(ReferenceLog.timestamp(951_782_400), "2000-02-29T00:00:00Z", "2000 is a leap year")
        XCTAssertEqual(ReferenceLog.timestamp(1_709_251_199), "2024-02-29T23:59:59Z")
        XCTAssertEqual(ReferenceLog.timestamp(1_709_251_200), "2024-03-01T00:00:00Z")
        XCTAssertEqual(ReferenceLog.timestamp(2_147_483_648), "2038-01-19T03:14:08Z")
        XCTAssertEqual(ReferenceLog.timestamp(Int(Fixture.instant.timeIntervalSince1970)), Fixture.instantText)
    }

    /// "`at`, an ISO 8601 date-time in UTC": `yyyy-MM-ddTHH:mm:ssZ`, the same on every platform.
    func testTheWrittenDateTimeMatchesTheHandMadeCalendar() throws {
        var instants: [Int] = [
            0, -1, 1, 59, 60, 3_599, 3_600, 86_399, 86_400, 951_782_399, 951_782_400, 951_868_800,
            1_709_251_199, 1_709_251_200, 2_147_483_647, 2_147_483_648, 4_102_444_799, 4_102_444_800,
            -2_208_988_800, -2_203_891_200, Int(Fixture.instant.timeIntervalSince1970),
        ]
        var random = TestRandom(seed: 20_261_129)
        for _ in 0..<3_000 {
            instants.append(random.within(-631_152_000...4_260_211_200))   // 1950 to 2105
        }
        for seconds in instants {
            let record = AnalyticsRecord(event: .appOpened, recordedAt: Date(timeIntervalSince1970: TimeInterval(seconds)))
            let text = try writtenAt(record)
            XCTAssertEqual(text, ReferenceLog.timestamp(seconds), "\(seconds) s")
            XCTAssertEqual(try decode(at: text).recordedAt, Date(timeIntervalSince1970: TimeInterval(seconds)), text)
        }
    }

    /// "When the event was noted, cut to the whole second": no fraction is kept in memory or written.
    func testNoFractionOfASecondIsKeptOrWritten() throws {
        var random = TestRandom(seed: 7)
        for _ in 0..<200 {
            let whole = random.within(0...2_000_000_000)
            let fraction = Double(random.within(1...999)) / 1_000
            let record = AnalyticsRecord(event: .driftViewed, recordedAt: Date(timeIntervalSince1970: Double(whole) + fraction))
            XCTAssertEqual(record.recordedAt.timeIntervalSince1970, Double(whole))
            let text = try writtenAt(record)
            XCTAssertEqual(text.count, 20, text)
            XCTAssertFalse(text.contains("."), text)
            XCTAssertEqual(text, ReferenceLog.timestamp(whole))
        }
    }

    /// "`at` must be exactly what `encode(to:)` writes for the date it names ... Anything else throws."
    func testOnlyTheExactWrittenFormOfADateTimeIsReadBack() throws {
        XCTAssertEqual(try decode(at: "2026-11-29T14:02:11Z").recordedAt, Fixture.instant)
        XCTAssertEqual(try decode(at: "0001-01-01T00:00:00Z").recordedAt, .distantPast)
        XCTAssertEqual(try decode(at: "4001-01-01T00:00:00Z").recordedAt, .distantFuture)
        let rejected = [
            "2026-11-29T14:02:11Zand more text",      // text after the date-time
            "2026-11-29T14:02:11Z ",
            " 2026-11-29T14:02:11Z",
            "2026-11-29T14:02:11+01:00",               // an offset
            "2026-11-29T14:02:11+00:00",
            "2026-11-29T14:02:11.5Z",                  // a fraction of a second
            "2026-11-29T14:02:11.000Z",
            "2026-02-30T00:00:00Z",                    // a date that does not exist
            "2026-11-29T14:02:60Z",
            "2026-11-29T24:00:00Z",
            "2026-13-01T00:00:00Z",
            "9999-12-31T23:59:59Z",                    // outside the range a record can hold
            "0000-01-01T00:00:00Z",
            "2026-11-29t14:02:11z",
            "2026-11-29 14:02:11Z",
            "2026-11-29T14:02:11",
            "2026-11-29",
            "20261129T140211Z",
            "1795960931",
            "",
        ]
        for text in rejected {
            XCTAssertThrowsError(try decode(at: text), text)
        }
    }

    /// A line whose date-time is not in the written form is one more unreadable line; it hides nothing else.
    func testALineWithAForeignDateTimeIsCountedAsUnreadableAndLeftInPlace() throws {
        let temp = try TemporaryDirectory()
        defer { temp.remove() }
        let url = temp.file("events.jsonl")
        let existing = """
        {"at":"2026-11-28T09:00:00Z","name":"app_opened"}
        {"at":"2026-11-28T10:00:00+01:00","name":"drift_viewed"}
        {"at":"2026-11-28T09:00:01.250Z","name":"drill_opened"}

        """
        try Data(existing.utf8).write(to: url)
        let sink = Fixture.sink(at: url)
        sink.record(.exportRequested)
        let log = try sink.storedLog()
        XCTAssertEqual(log.records.map(\.event), [.appOpened, .exportRequested])
        XCTAssertEqual(log.unreadableLineCount, 2)
        XCTAssertEqual(try sink.storedText(), existing + ReferenceLog.line(.exportRequested, at: Int(Fixture.instant.timeIntervalSince1970)) + "\n")
    }
}
