import Core
import XCTest
@testable import Entitlements

/// Spec §1, Guideline 3.1.2: the paywall states "the trial end date". These tests check the date arithmetic
/// against dates worked out with integer arithmetic (`CivilDate`), not with Foundation's `Calendar`, and against
/// the way the App Store counts periods: fixed 24-hour days, Gregorian months and years.
final class StorePeriodArithmeticTests: XCTestCase {
    private func utcCalendar(_ identifier: Calendar.Identifier = .gregorian) throws -> Calendar {
        var calendar = Calendar(identifier: identifier)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        return calendar
    }

    // MARK: Days

    /// Every start day from 1 January 2026 to 31 December 2028 (a leap year included), at three times of day:
    /// an N-day period ends exactly N × 86 400 s later, on the calendar day integer arithmetic says.
    func testDayPeriodsMatchIntegerDateArithmeticOnEveryDayOfThreeYears() throws {
        let calendar = try utcCalendar()
        let firstDay = CivilDate.daysSinceEpoch(year: 2026, month: 1, day: 1)
        let lastDay = CivilDate.daysSinceEpoch(year: 2028, month: 12, day: 31)
        XCTAssertEqual(lastDay - firstDay + 1, 365 + 365 + 366)
        var checked = 0
        for dayNumber in firstDay...lastDay {
            let (year, month, day) = CivilDate.civil(daysSinceEpoch: dayNumber)
            for (hour, minute) in [(0, 0), (12, 0), (23, 59)] {
                let start = CivilDate.utcDate(year: year, month: month, day: day, hour: hour, minute: minute)
                for count in [1, 3, 7, 14, 30] {
                    let period = try XCTUnwrap(StorePeriod.days(count))
                    let end = try XCTUnwrap(period.date(after: start, calendar: calendar))
                    XCTAssertEqual(end.timeIntervalSince(start), TimeInterval(count * 86_400))
                    let expected = CivilDate.civil(daysSinceEpoch: dayNumber + count)
                    XCTAssertEqual(CivilDate.utcParts(end), [expected.year, expected.month, expected.day, hour, minute])
                    checked += 1
                }
            }
        }
        XCTAssertEqual(checked, 1_096 * 3 * 5)
    }

    /// The trial end date in the disclosure, for every start day of 2027 and 2028, read back from the text.
    func testTheDisclosedTrialEndDateIsSevenDaysOnForEveryDayOfTwoYears() throws {
        let calendar = try utcCalendar()
        let months = ["January", "February", "March", "April", "May", "June", "July", "August", "September",
                      "October", "November", "December"]
        let firstDay = CivilDate.daysSinceEpoch(year: 2027, month: 1, day: 1)
        for offset in 0..<(365 + 366) {
            let (year, month, day) = CivilDate.civil(daysSinceEpoch: firstDay + offset)
            let now = CivilDate.utcDate(year: year, month: month, day: day, hour: 18, minute: 45)
            let disclosure = PaywallDisclosure.make(offer: .simulatedAnnual, now: now, calendar: calendar,
                                                    locale: Locale(identifier: "en_GB"))
            let expected = CivilDate.civil(daysSinceEpoch: firstDay + offset + 7)
            let expectedText = "\(expected.day) \(months[expected.month - 1]) \(expected.year)"
            XCTAssertEqual(disclosure.trialEndDateText, expectedText)
            XCTAssertTrue(disclosure.lines.contains { $0.contains("the free trial ends on \(expectedText).") })
            XCTAssertTrue(disclosure.isComplete)
        }
    }

    // MARK: Months and years

    /// "One month after 31 January is the last day of February": month and year periods clamp to the last day of
    /// a shorter month. Expected dates come from a days-in-month table.
    func testMonthAndYearPeriodsClampToTheEndOfTheMonth() throws {
        let calendar = try utcCalendar()
        for year in [2026, 2027, 2028] {
            for month in 1...12 {
                for day in [1, 15, 28, 29, 30, 31] where day <= CivilDate.daysInMonth(year: year, month: month) {
                    let start = CivilDate.utcDate(year: year, month: month, day: day, hour: 9, minute: 30)
                    for count in [1, 3, 12] {
                        let end = try XCTUnwrap(try XCTUnwrap(StorePeriod.months(count)).date(after: start, calendar: calendar))
                        let monthIndex = (month - 1) + count
                        let endYear = year + monthIndex / 12
                        let endMonth = monthIndex % 12 + 1
                        let endDay = min(day, CivilDate.daysInMonth(year: endYear, month: endMonth))
                        XCTAssertEqual(CivilDate.utcParts(end), [endYear, endMonth, endDay, 9, 30],
                                       "\(count) months after \(year)-\(month)-\(day)")
                    }
                    let yearEnd = try XCTUnwrap(StorePeriod.oneYear.date(after: start, calendar: calendar))
                    let clamped = min(day, CivilDate.daysInMonth(year: year + 1, month: month))
                    XCTAssertEqual(CivilDate.utcParts(yearEnd), [year + 1, month, clamped, 9, 30])
                }
            }
        }
    }

    /// A billing month is a Gregorian month whatever calendar the runner's device displays. (A Hebrew year from
    /// 15 January 2027 would end on 4 February 2028, twenty days late.)
    func testPeriodsAreCountedOnTheGregorianCalendarWhateverCalendarTheDeviceUses() throws {
        let gregorian = try utcCalendar()
        let start = CivilDate.utcDate(year: 2027, month: 1, day: 15, hour: 12)
        let identifiers: [Calendar.Identifier] = [.hebrew, .islamicUmmAlQura, .islamicCivil, .persian, .chinese,
                                                  .coptic, .indian, .buddhist, .japanese, .iso8601]
        let periods: [StorePeriod] = [.sevenDays, .oneMonth, .oneYear, try XCTUnwrap(StorePeriod.months(3)),
                                      try XCTUnwrap(StorePeriod.days(30))]
        for identifier in identifiers {
            let deviceCalendar = try utcCalendar(identifier)
            for period in periods {
                XCTAssertEqual(period.date(after: start, calendar: deviceCalendar), period.date(after: start, calendar: gregorian),
                               "\(period.displayText) on a \(identifier) calendar")
            }
        }
        XCTAssertEqual(CivilDate.utcParts(try XCTUnwrap(StorePeriod.oneMonth.date(after: start, calendar: try utcCalendar(.hebrew)))),
                       [2027, 2, 15, 12, 0])
        XCTAssertEqual(CivilDate.utcParts(try XCTUnwrap(StorePeriod.oneYear.date(after: start, calendar: try utcCalendar(.hebrew)))),
                       [2028, 1, 15, 12, 0])
    }

    /// The simulated provider's renewal date follows the same rule.
    func testTheSimulatedProviderRenewsOnTheGregorianDateOnAHebrewCalendarDevice() async throws {
        let start = CivilDate.utcDate(year: 2027, month: 1, day: 15, hour: 12)
        let provider = StaticEntitlementProvider(
            offers: [SubscriptionOffer.simulatedMonthly, SubscriptionOffer.simulatedAnnual.withoutTrial()],
            clock: ManualDateProvider(start),
            calendar: try utcCalendar(.hebrew)
        )
        _ = try await provider.purchase(productID: ProProduct.annual.productID)
        let annual = await provider.currentState()
        XCTAssertEqual(CivilDate.utcParts(try XCTUnwrap(annual.expiresAt)), [2028, 1, 15, 12, 0])
        _ = try await provider.purchase(productID: ProProduct.monthly.productID)
        let monthly = await provider.currentState()
        XCTAssertEqual(CivilDate.utcParts(try XCTUnwrap(monthly.expiresAt)), [2027, 2, 15, 12, 0])
    }

    /// The disclosure on a device with a non-Gregorian calendar: the instant is the store's, the text is the
    /// runner's own calendar, and the disclosure is still complete.
    func testTheDisclosureOnANonGregorianDeviceStatesTheSameInstantInTheDevicesCalendar() throws {
        let now = CivilDate.utcDate(year: 2027, month: 1, day: 8, hour: 12)
        let hebrew = try utcCalendar(.hebrew)
        let onHebrew = PaywallDisclosure.make(offer: .simulatedAnnual, now: now, calendar: hebrew, locale: Locale(identifier: "en_GB"))
        let onGregorian = PaywallDisclosure.make(offer: .simulatedAnnual, now: now, calendar: try utcCalendar(),
                                                 locale: Locale(identifier: "en_GB"))
        XCTAssertEqual(onHebrew.trialEndDate, onGregorian.trialEndDate)
        XCTAssertEqual(CivilDate.utcParts(try XCTUnwrap(onHebrew.trialEndDate)), [2027, 1, 15, 12, 0])
        XCTAssertEqual(onGregorian.trialEndDateText, "15 January 2027")
        let hebrewText = try XCTUnwrap(onHebrew.trialEndDateText)
        XCTAssertNotEqual(hebrewText, "15 January 2027", "written in the device's calendar")
        XCTAssertTrue(hebrewText.contains("5787"), hebrewText)
        XCTAssertTrue(onHebrew.isComplete)
        XCTAssertTrue(onGregorian.isComplete)
    }

    // MARK: Edges

    func testAbsurdlyLongPeriodsGiveNoDateRatherThanAWrongOne() throws {
        let calendar = try utcCalendar()
        let start = CivilDate.utcDate(year: 2027, month: 1, day: 1)
        XCTAssertNil(try XCTUnwrap(StorePeriod.days(Int.max)).date(after: start, calendar: calendar))
        XCTAssertNil(StorePeriod.weeks(Int.max))
        XCTAssertNil(StorePeriod.sevenDays.multiplied(by: Int.max))
        XCTAssertNil(StorePeriod.sevenDays.multiplied(by: 0))
        XCTAssertEqual(StorePeriod.sevenDays.multiplied(by: 2), StorePeriod.days(14))
        // A trial whose end cannot be computed leaves the disclosure incomplete, so it cannot be sold.
        let endless = SubscriptionOffer(productID: ProProduct.annual.productID, displayName: "Formline Pro Annual",
                                        displayPrice: "€39.99", period: .annual,
                                        trial: TrialTerms(duration: try XCTUnwrap(StorePeriod.days(Int.max))))
        let disclosure = PaywallDisclosure.make(offer: endless, now: start, calendar: calendar, locale: Locale(identifier: "en_GB"))
        XCTAssertEqual(disclosure.missingElements, [.trialEndDate])
        XCTAssertFalse(disclosure.isComplete)
    }

    /// ISO 8601 durations that are not one of the four simple shapes must not parse (a minute is not a month).
    func testDurationsThatAreNotSimplePeriodsDoNotParse() {
        for text in ["", "P", "P1", "1M", "PT1M", "P1M1D", "P-1M", "P+1M", "P0D", "P0W", "P0M", "P0Y", "P1.5M", "P1H", "p1m",
                     "P1m", "P 1M", "P1M ", "P٧D", "P99999999999999999999D", "PM", "PW"] {
            XCTAssertNil(StorePeriod(iso8601: text), "\"\(text)\"")
        }
        XCTAssertEqual(StorePeriod(iso8601: "P1W"), .sevenDays)
        XCTAssertEqual(StorePeriod(iso8601: "P7D"), .sevenDays)
        XCTAssertEqual(StorePeriod(iso8601: "P12M"), StorePeriod.months(12))
    }
}
