import Foundation

/// Text form of dates in an export: UTC, ISO 8601, to the millisecond (`2026-03-01T07:30:05.250Z`).
/// Written in plain integer arithmetic so every platform produces and reads exactly the same text.
public enum ExportTimestamp {
    private static let millisecondsPerDay: Int64 = 86_400_000
    /// 0001-01-01T00:00:00.000Z … 9999-12-31T23:59:59.999Z, in milliseconds since 1970. Dates outside are clamped.
    private static let supportedRange: ClosedRange<Int64> = -62_135_596_800_000...253_402_300_799_999

    /// The date as `yyyy-MM-ddTHH:mm:ss.SSSZ` in UTC, rounded to the nearest millisecond. Dates outside the
    /// years 1 to 9999 are clamped to that range.
    public static func string(from date: Date) -> String {
        let total = milliseconds(from: date)
        var days = total / millisecondsPerDay
        var millisecondOfDay = total % millisecondsPerDay
        if millisecondOfDay < 0 {
            millisecondOfDay += millisecondsPerDay
            days -= 1
        }
        let civil = civilDate(fromDaysSince1970: days)
        let hour = millisecondOfDay / 3_600_000
        let minute = (millisecondOfDay / 60_000) % 60
        let second = (millisecondOfDay / 1000) % 60
        let millisecond = millisecondOfDay % 1000
        return "\(padded(civil.year, 4))-\(padded(civil.month, 2))-\(padded(civil.day, 2))"
            + "T\(padded(hour, 2)):\(padded(minute, 2)):\(padded(second, 2)).\(padded(millisecond, 3))Z"
    }

    /// Reads the form `string(from:)` writes. The fraction may be missing or have 1–9 digits (digits beyond
    /// milliseconds are dropped). Returns `nil` for anything else, including dates that do not exist.
    public static func date(from string: String) -> Date? {
        let bytes = Array(string.utf8)
        guard bytes.count >= 20, bytes.last == UInt8(ascii: "Z"),
              bytes[4] == UInt8(ascii: "-"), bytes[7] == UInt8(ascii: "-"), bytes[10] == UInt8(ascii: "T"),
              bytes[13] == UInt8(ascii: ":"), bytes[16] == UInt8(ascii: ":"),
              let year = number(bytes[0..<4]), let month = number(bytes[5..<7]), let day = number(bytes[8..<10]),
              let hour = number(bytes[11..<13]), let minute = number(bytes[14..<16]), let second = number(bytes[17..<19]),
              (1...12).contains(month), (1...31).contains(day), hour < 24, minute < 60, second < 60
        else { return nil }

        var millisecond: Int64 = 0
        let fraction = bytes[19..<(bytes.count - 1)]
        if !fraction.isEmpty {
            guard fraction.first == UInt8(ascii: "."), (2...10).contains(fraction.count),
                  number(fraction.dropFirst()) != nil else { return nil }
            let digits = Array(fraction.dropFirst().prefix(3))
            guard let value = number(digits[...]) else { return nil }
            millisecond = value * [100, 10, 1][digits.count - 1]
        }

        let days = daysSince1970(year: year, month: month, day: day)
        let roundTrip = civilDate(fromDaysSince1970: days)
        guard roundTrip.year == year, roundTrip.month == month, roundTrip.day == day else { return nil }
        let total = days * millisecondsPerDay + hour * 3_600_000 + minute * 60_000 + second * 1000 + millisecond
        return Date(timeIntervalSince1970: Double(total) / 1000)
    }

    /// The date as whole milliseconds since 1970, rounded to nearest and clamped to the supported range.
    static func milliseconds(from date: Date) -> Int64 {
        let scaled = (date.timeIntervalSince1970 * 1000).rounded()
        guard scaled.isFinite else { return 0 }
        if scaled <= Double(supportedRange.lowerBound) { return supportedRange.lowerBound }
        if scaled >= Double(supportedRange.upperBound) { return supportedRange.upperBound }
        return Int64(scaled)
    }

    // Proleptic Gregorian calendar, after Howard Hinnant's `civil_from_days` / `days_from_civil`.

    static func civilDate(fromDaysSince1970 days: Int64) -> (year: Int64, month: Int64, day: Int64) {
        let shifted = days + 719_468
        let era = (shifted >= 0 ? shifted : shifted - 146_096) / 146_097
        let dayOfEra = shifted - era * 146_097
        let yearOfEra = (dayOfEra - dayOfEra / 1460 + dayOfEra / 36_524 - dayOfEra / 146_096) / 365
        let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
        let monthIndex = (5 * dayOfYear + 2) / 153
        let day = dayOfYear - (153 * monthIndex + 2) / 5 + 1
        let month = monthIndex < 10 ? monthIndex + 3 : monthIndex - 9
        let year = yearOfEra + era * 400 + (month <= 2 ? 1 : 0)
        return (year, month, day)
    }

    static func daysSince1970(year: Int64, month: Int64, day: Int64) -> Int64 {
        let adjustedYear = month <= 2 ? year - 1 : year
        let era = (adjustedYear >= 0 ? adjustedYear : adjustedYear - 399) / 400
        let yearOfEra = adjustedYear - era * 400
        let dayOfYear = (153 * (month > 2 ? month - 3 : month + 9) + 2) / 5 + day - 1
        let dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
        return era * 146_097 + dayOfEra - 719_468
    }

    private static func number(_ digits: ArraySlice<UInt8>) -> Int64? {
        guard !digits.isEmpty else { return nil }
        var value: Int64 = 0
        for byte in digits {
            guard byte >= UInt8(ascii: "0"), byte <= UInt8(ascii: "9") else { return nil }
            value = value * 10 + Int64(byte - UInt8(ascii: "0"))
        }
        return value
    }

    private static func padded(_ value: Int64, _ width: Int) -> String {
        let digits = String(value)
        return String(repeating: "0", count: max(0, width - digits.count)) + digits
    }
}
