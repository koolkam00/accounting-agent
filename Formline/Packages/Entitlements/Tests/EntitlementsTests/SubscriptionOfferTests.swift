import XCTest
@testable import Entitlements

/// Spec §1: "No … weekly plans." Task rule: "No weekly plan can be represented as an offer the paywall will show:
/// `SubscriptionPeriod` rejects/filters weekly periods."
final class SubscriptionOfferTests: XCTestCase {
    private func product(_ id: String, period: StorePeriod?, price: String = "€5.99", name: String = "Plan",
                         intro: StoreIntroductoryOffer? = nil, eligible: Bool = false) -> StoreProductDescription {
        StoreProductDescription(productID: id, displayName: name, displayPrice: price, billingPeriod: period,
                                introductoryOffer: intro, isEligibleForIntroductoryOffer: eligible)
    }

    private let monthlyID = ProProduct.monthly.productID
    private let annualID = ProProduct.annual.productID

    // MARK: Product identifiers

    func testProductIdentifiers() {
        XCTAssertEqual(ProProduct.monthly.productID, "app.formline.pro.monthly")
        XCTAssertEqual(ProProduct.annual.productID, "app.formline.pro.annual")
        XCTAssertEqual(ProProduct.allProductIDs, ["app.formline.pro.monthly", "app.formline.pro.annual"])
        XCTAssertEqual(ProProduct.subscriptionGroupName, "Formline Pro")
        XCTAssertEqual(ProProduct(productID: "app.formline.pro.annual"), .annual)
        XCTAssertNil(ProProduct(productID: "app.formline.pro.weekly"))
        XCTAssertEqual(ProProduct.monthly.period, .monthly)
        XCTAssertEqual(ProProduct.annual.period, .annual)
    }

    // MARK: SubscriptionPeriod rejects weekly periods

    func testSubscriptionPeriodRejectsWeeklyPeriods() throws {
        XCTAssertNil(SubscriptionPeriod(.sevenDays))
        XCTAssertNil(SubscriptionPeriod(try XCTUnwrap(StorePeriod.weeks(1))), "weekly, as StoreKit testing reports it")
        XCTAssertNil(SubscriptionPeriod(try XCTUnwrap(StorePeriod.days(7))), "weekly, as the App Store reports it")
        XCTAssertNil(SubscriptionPeriod(try XCTUnwrap(StorePeriod(iso8601: "P1W"))), "weekly, as a .storekit file writes it")
    }

    func testSubscriptionPeriodAcceptsOnlyMonthlyAndAnnual() throws {
        XCTAssertEqual(SubscriptionPeriod(.oneMonth), .monthly)
        XCTAssertEqual(SubscriptionPeriod(.oneYear), .annual)
        XCTAssertEqual(SubscriptionPeriod(try XCTUnwrap(StorePeriod.months(12))), .annual)
        XCTAssertEqual(SubscriptionPeriod.allCases, [.monthly, .annual], "there is no case a weekly plan could use")

        for days in 1...400 {
            XCTAssertNil(SubscriptionPeriod(try XCTUnwrap(StorePeriod.days(days))), "\(days) days")
        }
        for weeks in 1...60 {
            XCTAssertNil(SubscriptionPeriod(try XCTUnwrap(StorePeriod.weeks(weeks))), "\(weeks) weeks")
        }
        for months in [2, 3, 6, 9, 11, 13, 24] {
            XCTAssertNil(SubscriptionPeriod(try XCTUnwrap(StorePeriod.months(months))), "\(months) months")
        }
        for years in [2, 3, 10] {
            XCTAssertNil(SubscriptionPeriod(try XCTUnwrap(StorePeriod.years(years))), "\(years) years")
        }
    }

    func testSubscriptionPeriodRoundTripsThroughItsStorePeriod() {
        for period in SubscriptionPeriod.allCases {
            XCTAssertEqual(SubscriptionPeriod(period.storePeriod), period)
            XCTAssertFalse(period.storePeriod.isWeekly)
        }
        XCTAssertEqual(SubscriptionPeriod.monthly.perPeriodPhrase, "per month")
        XCTAssertEqual(SubscriptionPeriod.annual.perPeriodPhrase, "per year")
        XCTAssertEqual(SubscriptionPeriod.monthly.renewalPhrase, "every month")
        XCTAssertEqual(SubscriptionPeriod.annual.renewalPhrase, "every year")
    }

    // MARK: StorePeriod

    func testStorePeriodStoresWeeksAsDays() throws {
        XCTAssertEqual(StorePeriod.weeks(1), StorePeriod.days(7))
        XCTAssertEqual(StorePeriod.weeks(1), .sevenDays)
        XCTAssertEqual(StorePeriod.weeks(2), StorePeriod.days(14))
        XCTAssertTrue(try XCTUnwrap(StorePeriod.weeks(1)).isWeekly)
        XCTAssertFalse(try XCTUnwrap(StorePeriod.weeks(2)).isWeekly)
        XCTAssertFalse(StorePeriod.oneMonth.isWeekly)
    }

    func testStorePeriodNeedsAPositiveCount() {
        XCTAssertNil(StorePeriod(unit: .day, count: 0))
        XCTAssertNil(StorePeriod(unit: .month, count: -1))
        XCTAssertNil(StorePeriod.weeks(0))
        XCTAssertNil(StorePeriod.weeks(Int.max), "overflow is refused, not trapped")
        XCTAssertNil(StorePeriod.sevenDays.multiplied(by: 0))
        XCTAssertNil(StorePeriod.sevenDays.multiplied(by: Int.max))
        XCTAssertEqual(StorePeriod.sevenDays.multiplied(by: 2), StorePeriod.days(14))
        XCTAssertEqual(StorePeriod.oneMonth.multiplied(by: 1), .oneMonth)
    }

    func testStorePeriodParsesTheDurationsAStoreKitFileUses() {
        XCTAssertEqual(StorePeriod(iso8601: "P1W"), .sevenDays)
        XCTAssertEqual(StorePeriod(iso8601: "P7D"), .sevenDays)
        XCTAssertEqual(StorePeriod(iso8601: "P2W"), StorePeriod.days(14))
        XCTAssertEqual(StorePeriod(iso8601: "P3D"), StorePeriod.days(3))
        XCTAssertEqual(StorePeriod(iso8601: "P1M"), .oneMonth)
        XCTAssertEqual(StorePeriod(iso8601: "P6M"), StorePeriod.months(6))
        XCTAssertEqual(StorePeriod(iso8601: "P1Y"), .oneYear)
        for invalid in ["", "P", "1W", "P1", "PW", "P0D", "P-1D", "P1X", "p1w", "P1w", "PT1H", "P1M2D", "P1.5M", " P1M", "P1M ", "P١M"] {
            XCTAssertNil(StorePeriod(iso8601: invalid), "\"\(invalid)\"")
        }
    }

    // MARK: OfferCatalog

    func testMonthlyAndAnnualProductsBecomeOffers() throws {
        let monthly = try OfferCatalog.offer(from: product(monthlyID, period: .oneMonth, price: "€5.99", name: "Formline Pro Monthly")).get()
        XCTAssertEqual(monthly, SubscriptionOffer(productID: monthlyID, displayName: "Formline Pro Monthly", displayPrice: "€5.99", period: .monthly))

        let annual = try OfferCatalog.offer(from: product(annualID, period: .oneYear, price: " €39.99 ", name: "")).get()
        XCTAssertEqual(annual.period, .annual)
        XCTAssertEqual(annual.displayPrice, "€39.99", "surrounding space is trimmed, the price itself is untouched")
        XCTAssertEqual(annual.displayName, "Formline Pro Annual", "falls back to the built-in name")
        XCTAssertNil(annual.trial)
        XCTAssertEqual(annual.id, annualID)
    }

    func testFreeTrialIsOfferedOnlyToAnEligibleCustomer() throws {
        let weekTrial = StoreIntroductoryOffer(paymentMode: .freeTrial, period: .weeks(1))
        let eligible = try OfferCatalog.offer(from: product(annualID, period: .oneYear, intro: weekTrial, eligible: true)).get()
        XCTAssertEqual(eligible.trial, .sevenDays)

        let sevenDayTrial = StoreIntroductoryOffer(paymentMode: .freeTrial, period: .days(7))
        let production = try OfferCatalog.offer(from: product(annualID, period: .oneYear, intro: sevenDayTrial, eligible: true)).get()
        XCTAssertEqual(production.trial, .sevenDays, "the App Store reports one week as 7 days")

        let used = try OfferCatalog.offer(from: product(annualID, period: .oneYear, intro: weekTrial, eligible: false)).get()
        XCTAssertNil(used.trial, "a runner who has used the trial is not promised one")

        let twoPeriods = StoreIntroductoryOffer(paymentMode: .freeTrial, period: .days(7), periodCount: 2)
        let longer = try OfferCatalog.offer(from: product(annualID, period: .oneYear, intro: twoPeriods, eligible: true)).get()
        XCTAssertEqual(longer.trial?.duration, StorePeriod.days(14))
    }

    private func rejection(_ description: StoreProductDescription) -> OfferRejection? {
        if case .failure(let rejection) = OfferCatalog.offer(from: description) { return rejection }
        return nil
    }

    func testWeeklyPlansAreNeverOffered() {
        // A weekly period on either real product identifier.
        for id in [monthlyID, annualID] {
            XCTAssertEqual(rejection(product(id, period: .weeks(1))), .periodNotOffered)
            XCTAssertEqual(rejection(product(id, period: .days(7))), .periodNotOffered)
            XCTAssertEqual(rejection(product(id, period: StorePeriod(iso8601: "P1W"))), .periodNotOffered)
        }
        // A weekly product under its own identifier.
        XCTAssertEqual(rejection(product("app.formline.pro.weekly", period: .weeks(1))), .unknownProduct)
        XCTAssertEqual(rejection(product("app.formline.pro.weekly", period: .oneMonth)), .unknownProduct)
    }

    func testNoDayBasedPeriodOfAnyLengthBecomesAnOffer() {
        for id in ProProduct.allProductIDs + ["app.formline.pro.weekly", "weekly"] {
            for days in 1...60 {
                let description = product(id, period: .days(days))
                XCTAssertNotNil(rejection(description), "\(id) every \(days) days")
                XCTAssertEqual(OfferCatalog.paywallOffers(from: [description]), [])
            }
        }
    }

    func testOtherRejections() {
        XCTAssertEqual(rejection(product(monthlyID, period: nil)), .periodNotOffered, "not a subscription, or an unknown unit")
        XCTAssertEqual(rejection(product(monthlyID, period: .oneYear)), .periodDoesNotMatchProduct)
        XCTAssertEqual(rejection(product(annualID, period: .oneMonth)), .periodDoesNotMatchProduct)
        XCTAssertEqual(rejection(product(monthlyID, period: .months(3))), .periodNotOffered)
        XCTAssertEqual(rejection(product(monthlyID, period: .oneMonth, price: "  ")), .missingPrice)
        XCTAssertEqual(rejection(product("", period: .oneMonth)), .unknownProduct)
    }

    /// Contract C7: "no discounts presented as time-limited". A reduced introductory price is a discount the
    /// paywall has no honest line for, so the plan is not shown to a customer who would get it.
    func testIntroductoryTermsThePaywallCannotStateAreRefused() {
        let payAsYouGo = StoreIntroductoryOffer(paymentMode: .payAsYouGo, period: .oneMonth, periodCount: 3)
        let payUpFront = StoreIntroductoryOffer(paymentMode: .payUpFront, period: .months(3))
        let unknownMode = StoreIntroductoryOffer(paymentMode: .unknown, period: .oneMonth)
        let trialOfUnknownLength = StoreIntroductoryOffer(paymentMode: .freeTrial, period: nil)
        let trialOfNoPeriods = StoreIntroductoryOffer(paymentMode: .freeTrial, period: .sevenDays, periodCount: 0)
        for intro in [payAsYouGo, payUpFront, unknownMode, trialOfUnknownLength, trialOfNoPeriods] {
            XCTAssertEqual(rejection(product(annualID, period: .oneYear, intro: intro, eligible: true)), .introductoryTermsNotDisclosable)
            // A customer who would NOT get the introductory terms pays the plain price, which can be stated.
            XCTAssertNil(rejection(product(annualID, period: .oneYear, intro: intro, eligible: false)))
        }
    }

    func testPaywallOffersAreFilteredAndOrderedMonthlyThenAnnual() {
        let weekTrial = StoreIntroductoryOffer(paymentMode: .freeTrial, period: .weeks(1))
        let fromStore = [
            product("app.formline.pro.weekly", period: .weeks(1), price: "€1.99"),
            product(annualID, period: .oneYear, price: "€39.99", name: "Formline Pro Annual", intro: weekTrial, eligible: true),
            product("app.formline.lifetime", period: nil, price: "€99.99"),
            product(monthlyID, period: .oneMonth, price: "€5.99", name: "Formline Pro Monthly"),
        ]
        let offers = OfferCatalog.paywallOffers(from: fromStore)
        XCTAssertEqual(offers, SubscriptionOffer.simulatedCatalog)
        XCTAssertEqual(offers.map(\.productID), ProProduct.allProductIDs)

        XCTAssertEqual(OfferCatalog.paywallOffers(from: []), [])
        // A misconfigured store (the monthly product set to bill weekly) loses that plan and keeps the other.
        let misconfigured = [product(monthlyID, period: .weeks(1)), product(annualID, period: .oneYear, price: "€39.99")]
        XCTAssertEqual(OfferCatalog.paywallOffers(from: misconfigured).map(\.productID), [annualID])
        // Duplicates collapse to one offer per product.
        let duplicated = [product(monthlyID, period: .oneMonth), product(monthlyID, period: .oneMonth)]
        XCTAssertEqual(OfferCatalog.paywallOffers(from: duplicated).count, 1)
    }

    // MARK: Simulated offers

    func testSimulatedCatalogIsMonthlyAndAnnualWithATrialOnAnnualOnly() {
        XCTAssertEqual(SubscriptionOffer.simulatedCatalog.map(\.productID), ProProduct.allProductIDs)
        XCTAssertEqual(SubscriptionOffer.simulatedMonthly.period, .monthly)
        XCTAssertNil(SubscriptionOffer.simulatedMonthly.trial)
        XCTAssertEqual(SubscriptionOffer.simulatedAnnual.period, .annual)
        XCTAssertEqual(SubscriptionOffer.simulatedAnnual.trial, .sevenDays, "annual has a 7-day free trial")
        XCTAssertEqual(SubscriptionOffer.simulatedAnnual.trial?.duration.displayText, "7 days")
        XCTAssertNil(SubscriptionOffer.simulatedAnnual.withoutTrial().trial)
        XCTAssertEqual(SubscriptionOffer.simulatedAnnual.withoutTrial().displayPrice, "€39.99")
    }
}
