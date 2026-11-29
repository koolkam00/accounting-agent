import XCTest
@testable import Entitlements

/// The paywall shows the calendar DATE a trial ends, so the arithmetic has to be right at month ends, year ends,
/// leap days, daylight-saving changes and close to midnight.
final class TrialEndDateTests: XCTestCase {
    private func end(of trial: TrialTerms, from start: (Int, Int, Int), hour: Int = 12, minute: Int = 0,
                     in calendar: Calendar) throws -> [Int] {
        let startDate = try TestTime.date(start.0, start.1, start.2, hour: hour, minute: minute, in: calendar)
        let endDate = try XCTUnwrap(trial.endDate(startingAt: startDate, calendar: calendar))
        return TestTime.parts(endDate, in: calendar)
    }

    // MARK: 7-day trial

    func testSevenDayTrialAcrossAYearBoundary() throws {
        let calendar = try TestTime.calendar()
        XCTAssertEqual(try end(of: .sevenDays, from: (2026, 12, 28), in: calendar), [2027, 1, 4, 12, 0])
        XCTAssertEqual(try end(of: .sevenDays, from: (2026, 12, 25), in: calendar), [2027, 1, 1, 12, 0])
        XCTAssertEqual(try end(of: .sevenDays, from: (2026, 12, 31), hour: 23, minute: 59, in: calendar), [2027, 1, 7, 23, 59])
        XCTAssertEqual(try end(of: .sevenDays, from: (2026, 12, 24), in: calendar), [2026, 12, 31, 12, 0], "last day of the year")
    }

    func testSevenDayTrialAcrossMonthBoundaries() throws {
        let calendar = try TestTime.calendar()
        XCTAssertEqual(try end(of: .sevenDays, from: (2027, 1, 28), in: calendar), [2027, 2, 4, 12, 0])
        XCTAssertEqual(try end(of: .sevenDays, from: (2027, 4, 24), in: calendar), [2027, 5, 1, 12, 0], "April has 30 days")
        XCTAssertEqual(try end(of: .sevenDays, from: (2027, 5, 25), in: calendar), [2027, 6, 1, 12, 0], "May has 31 days")
        XCTAssertEqual(try end(of: .sevenDays, from: (2027, 6, 10), in: calendar), [2027, 6, 17, 12, 0], "inside one month")
    }

    func testSevenDayTrialAcrossTheEndOfFebruary() throws {
        let calendar = try TestTime.calendar()
        XCTAssertEqual(try end(of: .sevenDays, from: (2027, 2, 25), in: calendar), [2027, 3, 4, 12, 0], "2027 is not a leap year")
        XCTAssertEqual(try end(of: .sevenDays, from: (2028, 2, 25), in: calendar), [2028, 3, 3, 12, 0], "2028 is a leap year")
        XCTAssertEqual(try end(of: .sevenDays, from: (2028, 2, 22), in: calendar), [2028, 2, 29, 12, 0], "ends on the leap day")
    }

    // MARK: Other lengths the store can report

    func testOtherDayAndWeekLengths() throws {
        let calendar = try TestTime.calendar()
        let threeDays = TrialTerms(duration: try XCTUnwrap(StorePeriod.days(3)))
        let twoWeeks = TrialTerms(duration: try XCTUnwrap(StorePeriod.weeks(2)))
        XCTAssertEqual(try end(of: threeDays, from: (2026, 12, 30), in: calendar), [2027, 1, 2, 12, 0])
        XCTAssertEqual(try end(of: twoWeeks, from: (2026, 12, 20), in: calendar), [2027, 1, 3, 12, 0])
    }

    func testMonthLongTrialsClampToTheLastDayOfAShorterMonth() throws {
        let calendar = try TestTime.calendar()
        let oneMonth = TrialTerms(duration: .oneMonth)
        XCTAssertEqual(try end(of: oneMonth, from: (2027, 1, 31), in: calendar), [2027, 2, 28, 12, 0])
        XCTAssertEqual(try end(of: oneMonth, from: (2028, 1, 31), in: calendar), [2028, 2, 29, 12, 0])
        XCTAssertEqual(try end(of: oneMonth, from: (2026, 12, 15), in: calendar), [2027, 1, 15, 12, 0])
        let threeMonths = TrialTerms(duration: try XCTUnwrap(StorePeriod.months(3)))
        XCTAssertEqual(try end(of: threeMonths, from: (2026, 11, 30), in: calendar), [2027, 2, 28, 12, 0])
    }

    func testYearLongPeriodFromALeapDay() throws {
        let calendar = try TestTime.calendar()
        let oneYear = TrialTerms(duration: .oneYear)
        XCTAssertEqual(try end(of: oneYear, from: (2028, 2, 29), in: calendar), [2029, 2, 28, 12, 0])
        XCTAssertEqual(try end(of: oneYear, from: (2026, 12, 31), in: calendar), [2027, 12, 31, 12, 0])
    }

    // MARK: Time zones and daylight saving

    func testTheCalendarsTimeZoneDecidesTheDateNearMidnight() throws {
        let utc = try TestTime.calendar()
        let utcPlusOne = try TestTime.calendar(utcOffsetHours: 1)
        let utcMinusEight = try TestTime.calendar(utcOffsetHours: -8)
        // 23:30 UTC on 31 December 2026 is already 1 January in UTC+1 and still the afternoon in UTC−8.
        let now = try TestTime.date(2026, 12, 31, hour: 23, minute: 30, in: utc)

        let inUTC = PaywallDisclosure.make(offer: .simulatedAnnual, now: now, calendar: utc, locale: TestTime.britishEnglish)
        let inPlusOne = PaywallDisclosure.make(offer: .simulatedAnnual, now: now, calendar: utcPlusOne, locale: TestTime.britishEnglish)
        let inMinusEight = PaywallDisclosure.make(offer: .simulatedAnnual, now: now, calendar: utcMinusEight, locale: TestTime.britishEnglish)

        // The instant is the same everywhere …
        XCTAssertEqual(inUTC.trialEndDate, inPlusOne.trialEndDate)
        XCTAssertEqual(inUTC.trialEndDate, inMinusEight.trialEndDate)
        // … but the date the runner reads is their local one.
        XCTAssertEqual(inUTC.trialEndDateText, "7 January 2027")
        XCTAssertEqual(inPlusOne.trialEndDateText, "8 January 2027")
        XCTAssertEqual(inMinusEight.trialEndDateText, "7 January 2027")
        XCTAssertEqual(TestTime.parts(try XCTUnwrap(inPlusOne.trialEndDate), in: utcPlusOne), [2027, 1, 8, 0, 30])
        XCTAssertEqual(TestTime.parts(try XCTUnwrap(inMinusEight.trialEndDate), in: utcMinusEight), [2027, 1, 7, 15, 30])
    }

    /// The App Store's servers do not know the runner's time zone, so a 7-day trial is exactly 7 × 24 hours.
    /// Across a daylight-saving change the local clock time of the end is therefore an hour off the start's.
    func testSevenDaysAcrossADaylightSavingChangeAreStillExactly168Hours() throws {
        guard let berlin = TestTime.calendar(zone: "Europe/Berlin") else {
            throw XCTSkip("No time zone data for Europe/Berlin on this machine")
        }
        // Clocks go forward on 28 March 2027.
        let start = try TestTime.date(2027, 3, 24, hour: 9, in: berlin)
        let end = try XCTUnwrap(TrialTerms.sevenDays.endDate(startingAt: start, calendar: berlin))
        XCTAssertEqual(end.timeIntervalSince(start), 7 * 86_400, accuracy: 0.5)
        XCTAssertEqual(TestTime.parts(end, in: berlin), [2027, 3, 31, 10, 0], "an hour later on the local clock")

        // Clocks go back on 31 October 2027.
        let autumnStart = try TestTime.date(2027, 10, 28, hour: 9, in: berlin)
        let autumnEnd = try XCTUnwrap(TrialTerms.sevenDays.endDate(startingAt: autumnStart, calendar: berlin))
        XCTAssertEqual(autumnEnd.timeIntervalSince(autumnStart), 7 * 86_400, accuracy: 0.5)
        XCTAssertEqual(TestTime.parts(autumnEnd, in: berlin), [2027, 11, 4, 8, 0], "an hour earlier on the local clock")
    }

    /// The case that matters for the paywall: a trial started just after midnight in the week the clocks go back
    /// ends just BEFORE midnight seven days later, so the date the runner must be shown is one day earlier than
    /// "the same time a week from now". Stating the later date would promise a day the trial does not have.
    func testTheStatedTrialEndDateIsNeverLaterThanTheRealOneAcrossAClockChange() throws {
        guard let berlin = TestTime.calendar(zone: "Europe/Berlin") else {
            throw XCTSkip("No time zone data for Europe/Berlin on this machine")
        }
        let start = try TestTime.date(2027, 10, 28, hour: 0, minute: 30, in: berlin)
        let disclosure = PaywallDisclosure.make(offer: .simulatedAnnual, now: start, calendar: berlin, locale: TestTime.britishEnglish)
        let end = try XCTUnwrap(disclosure.trialEndDate)
        XCTAssertEqual(end.timeIntervalSince(start), 7 * 86_400, accuracy: 0.5)
        XCTAssertEqual(TestTime.parts(end, in: berlin), [2027, 11, 3, 23, 30])
        XCTAssertEqual(disclosure.trialEndDateText, "3 November 2027")
        XCTAssertTrue(disclosure.isComplete)
    }

    // MARK: Text

    func testDisclosureShowsTheEndDateForEveryStartDayAcrossAYearEnd() throws {
        let calendar = try TestTime.calendar()
        // Start days 20 December … 5 January; the expected end is always exactly 7 calendar days later.
        var start = try TestTime.date(2026, 12, 20, in: calendar)
        for _ in 0..<17 {
            let disclosure = PaywallDisclosure.make(offer: .simulatedAnnual, now: start, calendar: calendar, locale: TestTime.britishEnglish)
            let end = try XCTUnwrap(disclosure.trialEndDate)
            XCTAssertEqual(calendar.dateComponents([.day], from: start, to: end).day, 7)
            XCTAssertEqual(end.timeIntervalSince(start), 7 * 86_400, accuracy: 0.5)
            let text = try XCTUnwrap(disclosure.trialEndDateText)
            XCTAssertEqual(text, PaywallDisclosure.dateText(end, calendar: calendar, locale: TestTime.britishEnglish))
            XCTAssertTrue(try XCTUnwrap(disclosure.trialTerms).contains("ends on \(text)."))
            XCTAssertTrue(disclosure.isComplete)
            start = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: start))
        }
    }

    func testDurationText() throws {
        XCTAssertEqual(StorePeriod.sevenDays.displayText, "7 days")
        XCTAssertEqual(try XCTUnwrap(StorePeriod.days(1)).displayText, "1 day")
        XCTAssertEqual(try XCTUnwrap(StorePeriod.weeks(2)).displayText, "14 days")
        XCTAssertEqual(StorePeriod.oneMonth.displayText, "1 month")
        XCTAssertEqual(try XCTUnwrap(StorePeriod.months(3)).displayText, "3 months")
        XCTAssertEqual(StorePeriod.oneYear.displayText, "1 year")
    }
}
