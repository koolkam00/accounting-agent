import XCTest
@testable import Store

final class ExportTimestampTests: XCTestCase {
    func testWritesUTCISO8601ToTheMillisecond() {
        XCTAssertEqual(ExportTimestamp.string(from: Date(timeIntervalSince1970: 0)), "1970-01-01T00:00:00.000Z")
        XCTAssertEqual(ExportTimestamp.string(from: Date(timeIntervalSince1970: 1_780_000_000)), "2026-05-28T20:26:40.000Z")
        XCTAssertEqual(ExportTimestamp.string(from: Date(timeIntervalSince1970: 1_709_210_096.25)), "2024-02-29T12:34:56.250Z")
        XCTAssertEqual(ExportTimestamp.string(from: Date(timeIntervalSince1970: 951_782_400)), "2000-02-29T00:00:00.000Z")
        XCTAssertEqual(ExportTimestamp.string(from: Date(timeIntervalSince1970: -1.5)), "1969-12-31T23:59:58.500Z")
        XCTAssertEqual(ExportTimestamp.string(from: Date(timeIntervalSince1970: 4_102_444_799.999)), "2099-12-31T23:59:59.999Z")
    }

    func testReadsWhatItWritesAndTheShorterForms() {
        XCTAssertEqual(ExportTimestamp.date(from: "2026-05-28T20:26:40.000Z"), Date(timeIntervalSince1970: 1_780_000_000))
        XCTAssertEqual(ExportTimestamp.date(from: "2026-05-28T20:26:40Z"), Date(timeIntervalSince1970: 1_780_000_000))
        XCTAssertEqual(ExportTimestamp.date(from: "2024-02-29T12:34:56.25Z"), Date(timeIntervalSince1970: 1_709_210_096.25))
        XCTAssertEqual(ExportTimestamp.date(from: "2024-02-29T12:34:56.5Z"), Date(timeIntervalSince1970: 1_709_210_096.5))
        XCTAssertEqual(ExportTimestamp.date(from: "2024-02-29T12:34:56.250999Z"), Date(timeIntervalSince1970: 1_709_210_096.25))
        XCTAssertEqual(ExportTimestamp.date(from: "1969-12-31T23:59:58.500Z"), Date(timeIntervalSince1970: -1.5))
    }

    func testRejectsAnythingElse() {
        let invalid = [
            "", "2026-05-28", "2026-05-28T20:26:40", "2026-05-28 20:26:40Z", "2026-05-28T20:26:40+01:00",
            "2026-13-01T00:00:00Z", "2026-02-30T00:00:00Z", "2025-02-29T00:00:00Z", "2026-05-28T24:00:00Z",
            "2026-05-28T20:60:00Z", "2026-05-28T20:26:60Z", "2026-05-28T20:26:40.Z", "2026-05-28T20:26:40.12a4Z",
            "2026-05-28T20:26:40.1234567890Z", "20x6-05-28T20:26:40Z", "2026-00-10T00:00:00Z", "2026-01-00T00:00:00Z",
        ]
        for text in invalid {
            XCTAssertNil(ExportTimestamp.date(from: text), "\(text) must be rejected")
        }
    }

    /// Every whole millisecond survives a round trip exactly, across years, leap days and negative times.
    func testWholeMillisecondsRoundTripExactly() {
        var milliseconds: Int64 = -2_000_000_000_123
        while milliseconds < 4_200_000_000_000 {
            let date = Date(timeIntervalSince1970: Double(milliseconds) / 1000)
            let text = ExportTimestamp.string(from: date)
            XCTAssertEqual(ExportTimestamp.date(from: text), date, text)
            XCTAssertEqual(ExportTimestamp.milliseconds(from: date), milliseconds, text)
            milliseconds += 86_400_000 * 37 + 3_723_457
        }
    }

    /// Dates are rounded to the nearest millisecond: the round trip is within 0.0005 s (tolerance 0.000501 s).
    func testFinerDatesRoundToTheNearestMillisecond() throws {
        for offset in [0.000_49, 0.000_51, 0.123_456_789, 0.999_6] {
            let date = Date(timeIntervalSince1970: 1_780_000_000 + offset)
            let restored = try XCTUnwrap(ExportTimestamp.date(from: ExportTimestamp.string(from: date)))
            XCTAssertEqual(restored.timeIntervalSince1970, date.timeIntervalSince1970, accuracy: 0.000_501)
        }
        XCTAssertEqual(ExportTimestamp.string(from: Date(timeIntervalSince1970: 1_780_000_000.999_6)), "2026-05-28T20:26:41.000Z")
    }

    func testDatesOutsideTheFourDigitYearsAreClamped() {
        XCTAssertEqual(ExportTimestamp.string(from: Date(timeIntervalSince1970: -1e15)), "0001-01-01T00:00:00.000Z")
        XCTAssertEqual(ExportTimestamp.string(from: Date(timeIntervalSince1970: 1e15)), "9999-12-31T23:59:59.999Z")
        XCTAssertEqual(ExportTimestamp.string(from: Date(timeIntervalSince1970: .nan)), "1970-01-01T00:00:00.000Z")
        XCTAssertEqual(ExportTimestamp.string(from: Date(timeIntervalSince1970: .infinity)), "1970-01-01T00:00:00.000Z")
    }

    func testCalendarArithmeticAgreesInBothDirections() {
        XCTAssertEqual(ExportTimestamp.daysSince1970(year: 1970, month: 1, day: 1), 0)
        XCTAssertEqual(ExportTimestamp.daysSince1970(year: 2000, month: 3, day: 1), 11_017)
        for days in stride(from: Int64(-800_000), through: 3_000_000, by: 211) {
            let civil = ExportTimestamp.civilDate(fromDaysSince1970: days)
            XCTAssertEqual(ExportTimestamp.daysSince1970(year: civil.year, month: civil.month, day: civil.day), days)
            XCTAssertTrue((1...12).contains(civil.month) && (1...31).contains(civil.day))
        }
    }
}
