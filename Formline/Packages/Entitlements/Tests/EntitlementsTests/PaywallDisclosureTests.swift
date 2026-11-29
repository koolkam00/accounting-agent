import XCTest
@testable import Entitlements

/// Spec §1, Guideline 3.1.2: "The paywall states price, period, the trial end date, a restore button, and how to
/// cancel."
final class PaywallDisclosureTests: XCTestCase {
    private let annual = SubscriptionOffer.simulatedAnnual
    private let monthly = SubscriptionOffer.simulatedMonthly

    private func annualDisclosure() throws -> PaywallDisclosure {
        let calendar = try TestTime.calendar()
        let now = try TestTime.date(2026, 12, 30, hour: 10, in: calendar)
        return PaywallDisclosure.make(offer: annual, now: now, calendar: calendar, locale: TestTime.britishEnglish)
    }

    private func monthlyDisclosure() throws -> PaywallDisclosure {
        let calendar = try TestTime.calendar()
        let now = try TestTime.date(2026, 12, 30, hour: 10, in: calendar)
        return PaywallDisclosure.make(offer: monthly, now: now, calendar: calendar, locale: TestTime.britishEnglish)
    }

    // MARK: What a complete disclosure says

    func testAnnualOfferWithTrialStatesEveryRequiredElement() throws {
        let calendar = try TestTime.calendar()
        let disclosure = try annualDisclosure()

        XCTAssertEqual(disclosure.priceAndPeriod, "€39.99 per year")

        let endDate = try XCTUnwrap(disclosure.trialEndDate)
        XCTAssertEqual(TestTime.parts(endDate, in: calendar), [2027, 1, 6, 10, 0], "7 days after 30 December 2026")
        let endText = try XCTUnwrap(disclosure.trialEndDateText)
        XCTAssertTrue(endText.contains("6"), endText)
        XCTAssertTrue(endText.contains("January"), endText)
        XCTAssertTrue(endText.contains("2027"), endText)
        XCTAssertFalse(endText.contains(":"), "a calendar date, not a time of day: \(endText)")

        XCTAssertEqual(
            disclosure.trialTerms,
            "Free for 7 days. If you start today, the free trial ends on \(endText). "
                + "You then pay €39.99 per year unless you cancel at least 24 hours before the trial ends."
        )
        XCTAssertEqual(disclosure.automaticRenewal, "The subscription renews automatically every year at €39.99 until you cancel.")
        XCTAssertEqual(
            disclosure.howToCancel,
            "Cancel any time in Settings › Apple Account › Subscriptions, at least 24 hours before renewal."
        )
        XCTAssertEqual(disclosure.restoreButtonTitle, "Restore purchases")
        XCTAssertEqual(disclosure.purchaseButtonTitle, "Start free trial")

        XCTAssertEqual(disclosure.lines, [
            disclosure.priceAndPeriod,
            try XCTUnwrap(disclosure.trialTerms),
            disclosure.automaticRenewal,
            disclosure.howToCancel,
        ])
        XCTAssertEqual(disclosure.allCopy, disclosure.lines + ["Start free trial", "Restore purchases"])
        XCTAssertEqual(disclosure.missingElements, [])
        XCTAssertTrue(disclosure.isComplete)
    }

    func testTrialEndDateIsWrittenInTheRunnersLocale() throws {
        let calendar = try TestTime.calendar()
        let now = try TestTime.date(2026, 12, 30, hour: 10, in: calendar)
        let british = PaywallDisclosure.make(offer: annual, now: now, calendar: calendar, locale: TestTime.britishEnglish)
        let american = PaywallDisclosure.make(offer: annual, now: now, calendar: calendar, locale: TestTime.americanEnglish)
        XCTAssertEqual(british.trialEndDate, american.trialEndDate)
        XCTAssertEqual(british.trialEndDateText, "6 January 2027")
        XCTAssertEqual(american.trialEndDateText, "January 6, 2027")
        XCTAssertTrue(american.isComplete)
    }

    func testMonthlyOfferWithoutTrialHasNoTrialLineAndIsComplete() throws {
        let disclosure = try monthlyDisclosure()
        XCTAssertEqual(disclosure.priceAndPeriod, "€5.99 per month")
        XCTAssertNil(disclosure.trialTerms)
        XCTAssertNil(disclosure.trialEndDate)
        XCTAssertNil(disclosure.trialEndDateText)
        XCTAssertEqual(disclosure.automaticRenewal, "The subscription renews automatically every month at €5.99 until you cancel.")
        XCTAssertEqual(disclosure.purchaseButtonTitle, "Subscribe")
        XCTAssertEqual(disclosure.lines.count, 3)
        XCTAssertTrue(disclosure.isComplete)
    }

    func testThePriceStringFromTheStoreIsShownUnchanged() throws {
        let calendar = try TestTime.calendar()
        let now = try TestTime.date(2027, 3, 1, in: calendar)
        for price in ["39,99 €", "$39.99", "¥4,800", "39.99 CHF", "R$ 149,90"] {
            let offer = SubscriptionOffer(productID: ProProduct.annual.productID, displayName: "Formline Pro Annual",
                                          displayPrice: price, period: .annual, trial: .sevenDays)
            let disclosure = PaywallDisclosure.make(offer: offer, now: now, calendar: calendar, locale: TestTime.britishEnglish)
            XCTAssertEqual(disclosure.priceAndPeriod, "\(price) per year")
            XCTAssertTrue(disclosure.automaticRenewal.contains(price))
            XCTAssertTrue(try XCTUnwrap(disclosure.trialTerms).contains("\(price) per year"))
            XCTAssertTrue(disclosure.isComplete, price)
        }
    }

    // MARK: isComplete is false when anything required is missing

    func testIncompleteWhenThePriceIsMissing() throws {
        var disclosure = try annualDisclosure()
        disclosure.priceAndPeriod = "per year"
        XCTAssertEqual(disclosure.missingElements, [.price])
        XCTAssertFalse(disclosure.isComplete)
    }

    func testIncompleteWhenThePeriodIsMissing() throws {
        var disclosure = try annualDisclosure()
        disclosure.priceAndPeriod = "€39.99"
        XCTAssertEqual(disclosure.missingElements, [.period])
        XCTAssertFalse(disclosure.isComplete)

        // The wrong period is as bad as none.
        disclosure.priceAndPeriod = "€39.99 per month"
        XCTAssertEqual(disclosure.missingElements, [.period])
    }

    func testIncompleteWhenPriceAndPeriodAreBlank() throws {
        var disclosure = try monthlyDisclosure()
        disclosure.priceAndPeriod = "  "
        XCTAssertEqual(disclosure.missingElements, [.price, .period])
        XCTAssertFalse(disclosure.isComplete)
        XCTAssertEqual(disclosure.lines.count, 2, "a blank line is not shown")
    }

    func testIncompleteWhenTheTrialEndDateIsMissing() throws {
        var noTerms = try annualDisclosure()
        noTerms.trialTerms = nil
        XCTAssertEqual(noTerms.missingElements, [.trialEndDate])
        XCTAssertFalse(noTerms.isComplete)

        var noDate = try annualDisclosure()
        noDate.trialEndDate = nil
        XCTAssertEqual(noDate.missingElements, [.trialEndDate])

        var noDateText = try annualDisclosure()
        noDateText.trialEndDateText = nil
        XCTAssertEqual(noDateText.missingElements, [.trialEndDate])

        // Trial terms that mention the trial but not the date it ends.
        var vague = try annualDisclosure()
        vague.trialTerms = "Free for 7 days, then €39.99 per year."
        XCTAssertEqual(vague.missingElements, [.trialEndDate])
        XCTAssertFalse(vague.isComplete)
    }

    func testIncompleteWhenTheRenewalStatementIsMissing() throws {
        var disclosure = try annualDisclosure()
        disclosure.automaticRenewal = ""
        XCTAssertEqual(disclosure.missingElements, [.automaticRenewal])
        XCTAssertFalse(disclosure.isComplete)
    }

    func testIncompleteWhenHowToCancelIsMissing() throws {
        var disclosure = try annualDisclosure()
        disclosure.howToCancel = ""
        XCTAssertEqual(disclosure.missingElements, [.howToCancel])
        XCTAssertFalse(disclosure.isComplete)

        // Saying that you can cancel is not saying how.
        disclosure.howToCancel = "Cancel any time."
        XCTAssertEqual(disclosure.missingElements, [.howToCancel])
    }

    func testIncompleteWhenTheRestoreButtonIsMissing() throws {
        var disclosure = try monthlyDisclosure()
        disclosure.restoreButtonTitle = " "
        XCTAssertEqual(disclosure.missingElements, [.restore])
        XCTAssertFalse(disclosure.isComplete)
    }

    func testEveryRequiredElementCanBeReportedMissing() throws {
        var disclosure = try annualDisclosure()
        disclosure.priceAndPeriod = ""
        disclosure.trialTerms = nil
        disclosure.automaticRenewal = ""
        disclosure.howToCancel = ""
        disclosure.restoreButtonTitle = ""
        XCTAssertEqual(Set(disclosure.missingElements), Set(PaywallDisclosure.Element.allCases))
        XCTAssertEqual(disclosure.lines, [])
    }

    func testAnOfferWithNoPriceFromTheStoreCannotBeSold() throws {
        let calendar = try TestTime.calendar()
        let now = try TestTime.date(2027, 3, 1, in: calendar)
        let offer = SubscriptionOffer(productID: ProProduct.monthly.productID, displayName: "Formline Pro Monthly",
                                      displayPrice: "  ", period: .monthly)
        let disclosure = PaywallDisclosure.make(offer: offer, now: now, calendar: calendar, locale: TestTime.britishEnglish)
        XCTAssertEqual(disclosure.missingElements, [.price, .period])
        XCTAssertFalse(disclosure.isComplete)
    }

    func testTrialLineIsNotShownForAnOfferWithoutATrial() throws {
        var disclosure = try monthlyDisclosure()
        disclosure.trialTerms = "Free for 7 days."
        XCTAssertFalse(disclosure.lines.contains("Free for 7 days."))
    }

    // MARK: Both simulated plans

    func testEverySimulatedOfferProducesACompleteDisclosure() throws {
        let calendar = try TestTime.calendar(utcOffsetHours: 1)
        let now = try TestTime.date(2027, 6, 15, in: calendar)
        for offer in SubscriptionOffer.simulatedCatalog {
            for locale in [TestTime.britishEnglish, TestTime.americanEnglish, Locale(identifier: "de_DE"), Locale(identifier: "fr_FR")] {
                let disclosure = PaywallDisclosure.make(offer: offer, now: now, calendar: calendar, locale: locale)
                XCTAssertTrue(disclosure.isComplete, "\(offer.productID) \(locale.identifier): \(disclosure.missingElements)")
                XCTAssertEqual(disclosure.offer, offer)
            }
        }
    }
}
