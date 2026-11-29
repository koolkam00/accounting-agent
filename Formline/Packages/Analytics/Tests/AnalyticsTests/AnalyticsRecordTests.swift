@testable import Analytics
import Core
import XCTest

final class AnalyticsRecordTests: XCTestCase {
    private func line(_ record: AnalyticsRecord) throws -> String {
        String(decoding: try AnalyticsLogFile.encode(record), as: UTF8.self)
    }

    private func decode(_ text: String) throws -> AnalyticsRecord {
        try JSONDecoder().decode(AnalyticsRecord.self, from: Data(text.utf8))
    }

    func testLogLineFormIsPinned() throws {
        let record = AnalyticsRecord(event: .captureStarted(view: .side, environment: .treadmill), recordedAt: Fixture.instant)
        XCTAssertEqual(try line(record), #"{"at":"2026-11-29T14:02:11Z","environment":"treadmill","name":"capture_started","view":"side"}"#)
        XCTAssertEqual(try line(AnalyticsRecord(event: .appOpened, recordedAt: Fixture.instant)),
                       #"{"at":"2026-11-29T14:02:11Z","name":"app_opened"}"#)
    }

    func testALineIsOneLineOfPlainText() throws {
        for event in AnalyticsEvent.allCases {
            let text = try line(AnalyticsRecord(event: event, recordedAt: Fixture.instant))
            XCTAssertFalse(text.contains("\n"))
            XCTAssertFalse(text.contains("\r"))
            XCTAssertTrue(text.utf8.allSatisfy { $0 >= 0x20 && $0 < 0x7F }, text)
            XCTAssertLessThan(text.utf8.count, 160, "a line this long would defeat the size limit's arithmetic")
        }
    }

    func testEveryPossibleEventSurvivesARoundTripAsARecord() throws {
        for (offset, event) in AnalyticsEvent.allCases.enumerated() {
            let record = AnalyticsRecord(event: event, recordedAt: Fixture.instant.addingTimeInterval(Double(offset)))
            XCTAssertEqual(try decode(try line(record)), record)
        }
    }

    /// "When the event was noted, cut to the whole second."
    func testRecordedAtIsCutToTheWholeSecond() throws {
        let record = AnalyticsRecord(event: .driftViewed, recordedAt: Fixture.instant.addingTimeInterval(0.999))
        XCTAssertEqual(record.recordedAt, Fixture.instant)
        XCTAssertEqual(AnalyticsRecord(event: .driftViewed, recordedAt: Date(timeIntervalSince1970: -0.5)).recordedAt,
                       Date(timeIntervalSince1970: -1), "cut downwards, also before 1970")
        XCTAssertEqual(try decode(try line(record)), record, "nothing is lost between memory and disk")
    }

    func testDatesThatCannotBeWrittenAreMadeSafe() throws {
        let odd: [Date] = [
            Date(timeIntervalSince1970: .nan), Date(timeIntervalSince1970: .infinity), Date(timeIntervalSince1970: -.infinity),
            Date(timeIntervalSince1970: 1e300), Date(timeIntervalSince1970: -1e300), .distantPast, .distantFuture,
        ]
        for date in odd {
            let record = AnalyticsRecord(event: .appOpened, recordedAt: date)
            XCTAssertTrue(record.recordedAt.timeIntervalSince1970.isFinite)
            XCTAssertGreaterThanOrEqual(record.recordedAt, .distantPast)
            XCTAssertLessThanOrEqual(record.recordedAt, .distantFuture)
            XCTAssertEqual(try decode(try line(record)), record, "\(date)")
        }
        XCTAssertEqual(AnalyticsRecord(event: .appOpened, recordedAt: Date(timeIntervalSince1970: .nan)).recordedAt,
                       Date(timeIntervalSince1970: 0))
    }

    func testLinesWithoutAReadableDateOrEventDoNotDecode() {
        let rejected = [
            #"{"name":"app_opened"}"#,
            #"{"at":"yesterday","name":"app_opened"}"#,
            #"{"at":1795960931,"name":"app_opened"}"#,
            #"{"at":"2026-11-29T14:02:11Z"}"#,
            #"{"at":"2026-11-29T14:02:11Z","name":"something_new"}"#,
            #"{"at":"2026-11-29T14:02:11Z","name":"capture_started","view":"side"}"#,
            #"not json"#,
            "",
        ]
        for text in rejected {
            XCTAssertThrowsError(try decode(text), text)
        }
    }
}
