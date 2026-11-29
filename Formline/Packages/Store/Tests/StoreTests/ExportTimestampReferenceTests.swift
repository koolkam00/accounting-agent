import XCTest
@testable import Store

/// `ExportTimestamp` does its own calendar arithmetic. These tests check it against Foundation's Gregorian
/// calendar and ISO 8601 formatter, which share no code with it.
final class ExportTimestampReferenceTests: XCTestCase {
    /// Small fixed linear congruential generator, so the sampled dates are the same on every run.
    private struct Sequence {
        var state: UInt64
        mutating func next(below bound: UInt64) -> UInt64 {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return (state >> 33) % bound
        }
    }

    private var utcCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return calendar
    }

    /// 3 000 whole-second dates between the years 1600 and 9998 (after the Gregorian reform, so Foundation's
    /// calendar and the proleptic one agree).
    func testTextMatchesFoundationsGregorianCalendarInUTC() {
        var sequence = Sequence(state: 20_260_301)
        let firstSecond: Int64 = -11_676_096_000   // 1600-01-01T00:00:00Z
        let span: UInt64 = 265_000_000_000          // about 8 397 years
        let calendar = utcCalendar
        for _ in 0..<3000 {
            let seconds = firstSecond + Int64(sequence.next(below: span))
            let date = Date(timeIntervalSince1970: Double(seconds))
            let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
            let expected = String(format: "%04ld-%02ld-%02ldT%02ld:%02ld:%02ld.000Z", parts.year ?? -1, parts.month ?? -1, parts.day ?? -1,
                                  parts.hour ?? -1, parts.minute ?? -1, parts.second ?? -1)
            XCTAssertEqual(ExportTimestamp.string(from: date), expected, "seconds since 1970: \(seconds)")
            XCTAssertEqual(ExportTimestamp.date(from: expected), date, expected)
        }
    }

    /// The reverse direction: dates built by Foundation from calendar fields are read back from text exactly.
    func testReadingMatchesDatesBuiltByFoundationFromCalendarFields() throws {
        let calendar = utcCalendar
        let days: [(Int, Int, Int)] = [
            (1600, 2, 29), (1700, 2, 28), (1700, 3, 1), (1900, 2, 28), (1969, 12, 31), (1970, 1, 1), (1999, 12, 31),
            (2000, 2, 29), (2024, 2, 29), (2025, 2, 28), (2026, 3, 1), (2038, 1, 19), (2100, 2, 28), (2100, 3, 1), (2400, 2, 29), (9999, 12, 31),
        ]
        for (year, month, day) in days {
            for (hour, minute, second) in [(0, 0, 0), (12, 34, 56), (23, 59, 59)] {
                let components = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: second)
                let built = try XCTUnwrap(calendar.date(from: components))
                let text = String(format: "%04ld-%02ld-%02ldT%02ld:%02ld:%02ldZ", year, month, day, hour, minute, second)
                XCTAssertEqual(ExportTimestamp.date(from: text), built, text)
                XCTAssertEqual(ExportTimestamp.string(from: built), text.dropLast() + ".000Z", text)
            }
        }
    }

    /// Whole-second dates read back identically through Foundation's own ISO 8601 parser.
    func testFoundationsISO8601ParserReadsTheTextBackToTheSameInstant() throws {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var sequence = Sequence(state: 7)
        for _ in 0..<500 {
            let seconds = Int64(sequence.next(below: 4_000_000_000)) - 1_000_000_000
            let date = Date(timeIntervalSince1970: Double(seconds))
            let text = ExportTimestamp.string(from: date)
            let parsed = try XCTUnwrap(formatter.date(from: text), text)
            XCTAssertEqual(parsed.timeIntervalSince1970, date.timeIntervalSince1970, accuracy: 0.000_5, text)
        }
    }

    /// Text is fixed-width and sorts in time order, so exported dates can be compared as strings.
    func testTextIsFixedWidthAndSortsInTimeOrder() {
        var sequence = Sequence(state: 99)
        var dates: [Date] = []
        for _ in 0..<400 {
            let milliseconds = Int64(sequence.next(below: 8_000_000_000_000)) - 3_000_000_000_000
            dates.append(Date(timeIntervalSince1970: Double(milliseconds) / 1000))
        }
        let texts = dates.map(ExportTimestamp.string(from:))
        for text in texts {
            XCTAssertEqual(text.utf8.count, 24, text)
        }
        let byTime = zip(dates, texts).sorted { $0.0 < $1.0 }.map(\.1)
        XCTAssertEqual(byTime, texts.sorted())
    }
}
