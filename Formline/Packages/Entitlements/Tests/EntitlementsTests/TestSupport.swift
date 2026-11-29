import Foundation
import XCTest
@testable import Entitlements

/// Fixed calendars and dates, so no test reads the wall clock or the machine's time zone.
enum TestTime {
    /// Gregorian calendar in a fixed-offset zone (no daylight saving).
    static func calendar(utcOffsetHours: Int = 0) throws -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: utcOffsetHours * 3600))
        return calendar
    }

    /// Gregorian calendar in a named zone, or `nil` when the machine has no data for it.
    static func calendar(zone identifier: String) -> Calendar? {
        guard let zone = TimeZone(identifier: identifier) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar
    }

    static func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12, minute: Int = 0, in calendar: Calendar) throws -> Date {
        let components = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)
        return try XCTUnwrap(calendar.date(from: components))
    }

    /// Year, month, day, hour and minute of `date` on `calendar`.
    static func parts(_ date: Date, in calendar: Calendar) -> [Int] {
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        return [c.year ?? 0, c.month ?? 0, c.day ?? 0, c.hour ?? 0, c.minute ?? 0]
    }

    static let britishEnglish = Locale(identifier: "en_GB")
    static let americanEnglish = Locale(identifier: "en_US")
}

/// Reads everything left in a stream. Returns only once the stream has finished.
func drain(_ stream: AsyncStream<EntitlementState>) async -> [EntitlementState] {
    var states: [EntitlementState] = []
    for await state in stream { states.append(state) }
    return states
}

/// Reads exactly `count` elements (fewer if the stream finishes first).
func take(_ count: Int, from stream: AsyncStream<EntitlementState>) async -> [EntitlementState] {
    var states: [EntitlementState] = []
    var iterator = stream.makeAsyncIterator()
    while states.count < count, let state = await iterator.next() {
        states.append(state)
    }
    return states
}
