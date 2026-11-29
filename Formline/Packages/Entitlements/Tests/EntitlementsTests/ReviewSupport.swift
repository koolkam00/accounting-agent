import Foundation
import XCTest
@testable import Entitlements

/// Helpers for the review tests. These tests check the package by routes that do not go through the code under
/// test: brute-force searches, reference models, calendar arithmetic done by hand, and scans of the sources.

/// SplitMix64 with a fixed seed: the same sequence on every machine and every run.
struct ReviewRandom: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func chance(_ numerator: Int, in denominator: Int) -> Bool {
        Int.random(in: 0..<denominator, using: &self) < numerator
    }

    mutating func pick<T>(_ values: [T]) -> T {
        values[Int.random(in: 0..<values.count, using: &self)]
    }
}

/// Proleptic Gregorian date arithmetic on plain integers (Howard Hinnant's `days_from_civil` and
/// `civil_from_days`), so expected dates are not computed with Foundation's `Calendar`.
enum CivilDate {
    /// Days since 1970-01-01 for a Gregorian year, month (1...12) and day.
    static func daysSinceEpoch(year: Int, month: Int, day: Int) -> Int {
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yearOfEra = y - era * 400
        let shiftedMonth = month > 2 ? month - 3 : month + 9
        let dayOfYear = (153 * shiftedMonth + 2) / 5 + day - 1
        let dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
        return era * 146_097 + dayOfEra - 719_468
    }

    /// Gregorian year, month and day for a number of days since 1970-01-01.
    static func civil(daysSinceEpoch days: Int) -> (year: Int, month: Int, day: Int) {
        let z = days + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let dayOfEra = z - era * 146_097
        let yearOfEra = (dayOfEra - dayOfEra / 1_460 + dayOfEra / 36_524 - dayOfEra / 146_096) / 365
        let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
        let shiftedMonth = (5 * dayOfYear + 2) / 153
        let day = dayOfYear - (153 * shiftedMonth + 2) / 5 + 1
        let month = shiftedMonth < 10 ? shiftedMonth + 3 : shiftedMonth - 9
        let year = yearOfEra + era * 400 + (month <= 2 ? 1 : 0)
        return (year, month, day)
    }

    static func isLeapYear(_ year: Int) -> Bool {
        (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
    }

    static func daysInMonth(year: Int, month: Int) -> Int {
        switch month {
        case 2: isLeapYear(year) ? 29 : 28
        case 4, 6, 9, 11: 30
        default: 31
        }
    }

    /// The instant of a UTC wall-clock time, from integers only.
    static func utcDate(year: Int, month: Int, day: Int, hour: Int = 0, minute: Int = 0) -> Date {
        let days = daysSinceEpoch(year: year, month: month, day: day)
        return Date(timeIntervalSince1970: TimeInterval(days * 86_400 + hour * 3_600 + minute * 60))
    }

    /// UTC year, month, day, hour and minute of an instant, from integers only.
    static func utcParts(_ date: Date) -> [Int] {
        let seconds = Int(date.timeIntervalSince1970.rounded(.down))
        let days = seconds >= 0 ? seconds / 86_400 : (seconds - 86_399) / 86_400
        let secondOfDay = seconds - days * 86_400
        let (year, month, day) = civil(daysSinceEpoch: days)
        return [year, month, day, secondOfDay / 3_600, (secondOfDay % 3_600) / 60]
    }
}

/// Where the package and the repository live on disk, found by walking up from this test file.
enum ReviewPaths {
    /// `Packages/Entitlements`.
    static func packageRoot(from filePath: String = #filePath) -> URL {
        URL(fileURLWithPath: filePath)
            .deletingLastPathComponent()   // EntitlementsTests
            .deletingLastPathComponent()   // Tests
            .deletingLastPathComponent()   // Entitlements
    }

    /// The `Formline` folder, or `nil` when the package has been moved out of the repository.
    static func formlineRoot(from filePath: String = #filePath) -> URL? {
        let candidate = packageRoot(from: filePath)
            .deletingLastPathComponent()   // Packages
            .deletingLastPathComponent()   // Formline
        let marker = candidate.appendingPathComponent("Resources/Formline.storekit")
        return FileManager.default.fileExists(atPath: marker.path) ? candidate : nil
    }

    /// Every `.swift` file under `directory`, as (path relative to `directory`, text), sorted by path.
    static func swiftFiles(under directory: URL) throws -> [(path: String, text: String)] {
        let enumerator = try XCTUnwrap(FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil))
        var files: [(path: String, text: String)] = []
        let prefix = directory.standardizedFileURL.path + "/"
        for case let url as URL in enumerator where url.pathExtension == "swift" {
            let path = url.standardizedFileURL.path
            let relative = path.hasPrefix(prefix) ? String(path.dropFirst(prefix.count)) : url.lastPathComponent
            files.append((relative, try String(contentsOf: url, encoding: .utf8)))
        }
        return files.sorted { $0.path < $1.path }
    }

    /// The package's own sources.
    static func packageSources() throws -> [(path: String, text: String)] {
        try swiftFiles(under: packageRoot().appendingPathComponent("Sources/Entitlements"))
    }
}

/// Every trigger the paywall policy can be asked about. `exhaustivenessCheck` stops compiling when a case is
/// added to `PaywallTrigger`, which is the reminder to add it to `all`.
enum ReviewTriggers {
    static var all: [PaywallTrigger] {
        AppFeature.allCases.map { PaywallTrigger.proFeatureTapped($0) }
            + [PaywallTrigger.seeProTappedInSettings]
            + AutomaticPaywallTrigger.allCases.map { PaywallTrigger.automatic($0) }
    }

    static func exhaustivenessCheck(_ trigger: PaywallTrigger) -> String {
        switch trigger {
        case .proFeatureTapped: "feature"
        case .seeProTappedInSettings: "settings"
        case .automatic: "automatic"
        }
    }
}
