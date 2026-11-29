import XCTest
@testable import Entitlements

/// Property tests for the two pure rule sets the StoreKit adapter hands everything to: which transactions grant
/// Pro (`EntitlementResolver`) and which store products become paywall offers (`OfferCatalog`). Inputs are
/// generated from a fixed seed; expectations are stated as invariants, not as a second copy of the code.
final class StoreRulesPropertyTests: XCTestCase {
    private let proIDs = ["app.formline.pro.monthly", "app.formline.pro.annual"]
    private let otherIDs = ["app.formline.pro.weekly", "app.formline.pro.lifetime", "app.formline.tip", "", "APP.FORMLINE.PRO.ANNUAL",
                            "app.formline.pro.annual ", "com.other.app.pro.annual"]

    private func randomTransaction(_ random: inout ReviewRandom) -> StoreTransactionDescription {
        StoreTransactionDescription(
            productID: random.chance(3, in: 4) ? random.pick(proIDs) : random.pick(otherIDs),
            isVerified: random.chance(2, in: 3),
            expiresAt: random.chance(4, in: 5) ? Date(timeIntervalSince1970: TimeInterval(Int.random(in: 1_700_000_000...1_900_000_000, using: &random))) : nil,
            revokedAt: random.chance(1, in: 5) ? Date(timeIntervalSince1970: 1_750_000_000) : nil,
            isUpgraded: random.chance(1, in: 6),
            isFreeTrial: random.chance(1, in: 3)
        )
    }

    // MARK: EntitlementResolver

    /// "Unverified transactions never grant Pro", stated as a search: in 4,000 random transaction lists, Pro is
    /// granted only when the list holds a verified, unrevoked, non-upgraded transaction for one of the two
    /// products, and the state then describes one of exactly those transactions.
    func testProIsGrantedOnlyOnTheStrengthOfAVerifiedLiveFormlineTransaction() {
        var random = ReviewRandom(seed: 0x5EED_0001)
        var proCount = 0
        var freeCount = 0
        for _ in 0..<4_000 {
            let transactions = (0..<Int.random(in: 0...6, using: &random)).map { _ in randomTransaction(&random) }
            let state = EntitlementResolver.state(from: transactions)
            let good = transactions.filter { $0.isVerified && $0.revokedAt == nil && !$0.isUpgraded && proIDs.contains($0.productID) }
            XCTAssertEqual(state.tier == .pro, !good.isEmpty, "\(transactions)")
            if state.tier == .pro {
                proCount += 1
                XCTAssertTrue(good.contains { $0.productID == state.productID && $0.expiresAt == state.expiresAt && $0.isFreeTrial == state.isInTrial },
                              "the state must come from a granting transaction: \(state) from \(transactions)")
                let latest = good.map { $0.expiresAt ?? .distantPast }.max()
                XCTAssertEqual(state.expiresAt ?? .distantPast, latest, "the one that runs longest wins")
                XCTAssertEqual(state.trialEndsAt, state.isInTrial ? state.expiresAt : nil)
            } else {
                freeCount += 1
                XCTAssertEqual(state, .free)
                XCTAssertNil(state.productID)
                XCTAssertNil(state.expiresAt)
                XCTAssertFalse(state.isInTrial)
            }
            // The answer does not depend on the order the store lists them in.
            XCTAssertEqual(EntitlementResolver.state(from: transactions.reversed()), state)
            XCTAssertEqual(EntitlementResolver.state(from: transactions.shuffled(using: &random)), state)
        }
        XCTAssertGreaterThan(proCount, 500)
        XCTAssertGreaterThan(freeCount, 500)
    }

    /// Adding transactions that cannot grant Pro (unverified, revoked, upgraded, or another product) never
    /// changes the answer — in particular it never turns a free runner into a Pro one.
    func testTransactionsThatCannotGrantProNeverChangeTheAnswer() {
        var random = ReviewRandom(seed: 0x5EED_0002)
        for _ in 0..<2_000 {
            let transactions = (0..<Int.random(in: 0...4, using: &random)).map { _ in randomTransaction(&random) }
            let before = EntitlementResolver.state(from: transactions)
            var noise = randomTransaction(&random)
            switch Int.random(in: 0..<4, using: &random) {
            case 0: noise.isVerified = false
            case 1: noise.revokedAt = Date(timeIntervalSince1970: 1_760_000_000)
            case 2: noise.isUpgraded = true
            default: noise.productID = random.pick(otherIDs)
            }
            XCTAssertFalse(EntitlementResolver.grantsPro(noise))
            // Give the noise the latest expiry of all, so it would win if it were (wrongly) counted.
            noise.expiresAt = Date(timeIntervalSince1970: 2_000_000_000)
            XCTAssertEqual(EntitlementResolver.state(from: transactions + [noise]), before)
            XCTAssertEqual(EntitlementResolver.state(from: [noise] + transactions), before)
            XCTAssertEqual(EntitlementResolver.state(from: [noise, noise, noise]), .free)
        }
    }

    /// Found by the search above: two granting transactions for the same product and the same period, one a
    /// free trial and one paid, used to give a different state depending on which came first.
    func testATieBetweenATrialAndAPaidPeriodIsResolvedTheSameWayInEitherOrder() {
        let expiry = Date(timeIntervalSince1970: 1_800_000_000)
        for sharedExpiry in [expiry, nil] {
            let trial = StoreTransactionDescription(productID: proIDs[1], isVerified: true, expiresAt: sharedExpiry, isFreeTrial: true)
            let paid = StoreTransactionDescription(productID: proIDs[1], isVerified: true, expiresAt: sharedExpiry, isFreeTrial: false)
            let oneWay = EntitlementResolver.state(from: [trial, paid])
            let otherWay = EntitlementResolver.state(from: [paid, trial])
            XCTAssertEqual(oneWay, otherWay)
            XCTAssertFalse(oneWay.isInTrial, "the runner has been charged, so this is not shown as a trial")
            XCTAssertEqual(oneWay, .pro(productID: proIDs[1], expiresAt: sharedExpiry))
            // The same transaction listed twice (the adapter adds a fresh purchase to the store's list) is harmless.
            XCTAssertEqual(EntitlementResolver.state(from: [trial, trial]), EntitlementResolver.state(from: [trial]))
        }
    }

    // MARK: OfferCatalog

    private func randomPeriod(_ random: inout ReviewRandom) -> StorePeriod? {
        guard random.chance(9, in: 10) else { return nil }
        let unit = random.pick(StorePeriod.Unit.allCases)
        return StorePeriod(unit: unit, count: random.pick([1, 1, 1, 2, 3, 6, 7, 12, 14, 30, 365]))
    }

    /// A product the store might return. About half are well-formed Formline plans; the rest are wrong in one
    /// or more ways (another identifier, a weekly or odd period, no price, introductory terms of every kind).
    private func randomProduct(_ random: inout ReviewRandom) -> StoreProductDescription {
        let productID = random.chance(5, in: 6) ? random.pick(proIDs) : random.pick(otherIDs)
        var billingPeriod = randomPeriod(&random)
        if random.chance(2, in: 3) {
            billingPeriod = productID == "app.formline.pro.monthly" ? .oneMonth : .oneYear
        }
        var introductory: StoreIntroductoryOffer?
        if random.chance(1, in: 2) {
            introductory = StoreIntroductoryOffer(
                paymentMode: random.chance(1, in: 2) ? .freeTrial : random.pick(StoreIntroductoryOffer.PaymentMode.allCases),
                period: random.chance(1, in: 2) ? .sevenDays : randomPeriod(&random),
                periodCount: random.pick([1, 1, 1, 1, 2, 3, 0, -1])
            )
        }
        return StoreProductDescription(
            productID: productID,
            displayName: random.pick(["Formline Pro Monthly", "Formline Pro Annual", "", "  ", "Weekly Pass"]),
            displayPrice: random.pick(["€5.99", "€39.99", "$39.99", "39,99 €", "¥4,800", "", "   "]),
            billingPeriod: billingPeriod,
            introductoryOffer: introductory,
            isEligibleForIntroductoryOffer: random.chance(1, in: 2)
        )
    }

    /// Spec §1: "No … weekly plans". Whatever the store returns — 1,500 random catalogues, including weekly and
    /// day-based products under Formline's own identifiers — the paywall offers are at most the monthly and the
    /// annual plan, each billed as its identifier promises, each with a price, each with a complete disclosure.
    func testWhateverTheStoreReturnsThePaywallOffersAreMonthlyAndAnnualOnly() throws {
        var random = ReviewRandom(seed: 0x5EED_0003)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let now = CivilDate.utcDate(year: 2027, month: 3, day: 1, hour: 12)
        var offered = 0
        var withTrial = 0
        var weeklyProductsSeen = 0
        for _ in 0..<1_500 {
            let products = (0..<Int.random(in: 0...5, using: &random)).map { _ in randomProduct(&random) }
            weeklyProductsSeen += products.filter { $0.billingPeriod?.unit == .day }.count
            let offers = OfferCatalog.paywallOffers(from: products)
            XCTAssertLessThanOrEqual(offers.count, 2)
            XCTAssertEqual(offers.map(\.productID), proIDs.filter { id in offers.contains { $0.productID == id } }, "monthly first")
            for offer in offers {
                offered += 1
                XCTAssertEqual(offer.period, offer.productID == "app.formline.pro.monthly" ? .monthly : .annual)
                XCTAssertNotEqual(offer.period.storePeriod.unit, .day)
                XCTAssertFalse(offer.period.storePeriod.isWeekly)
                XCTAssertFalse(offer.displayPrice.trimmingCharacters(in: .whitespaces).isEmpty)
                XCTAssertFalse(offer.displayName.trimmingCharacters(in: .whitespaces).isEmpty)
                // It was built from a product that really is in the store's answer with that period.
                let sources = products.filter { $0.productID == offer.productID && $0.billingPeriod.flatMap(PlanPeriod.init) == offer.period }
                XCTAssertFalse(sources.isEmpty)
                if let trial = offer.trial {
                    withTrial += 1
                    XCTAssertTrue(sources.contains { source in
                        source.isEligibleForIntroductoryOffer && source.introductoryOffer?.paymentMode == .freeTrial
                            && source.introductoryOffer?.period?.multiplied(by: source.introductoryOffer?.periodCount ?? 0) == trial.duration
                    }, "a trial is shown only to an eligible customer, at its real length")
                }
                let disclosure = PaywallDisclosure.make(offer: offer, now: now, calendar: calendar, locale: Locale(identifier: "en_GB"))
                XCTAssertTrue(disclosure.isComplete, "\(offer): \(disclosure.missingElements)")
                for line in disclosure.allCopy {
                    XCTAssertEqual(PaywallCopyRules.violations(in: line), [], line)
                }
            }
        }
        XCTAssertGreaterThan(offered, 500)
        XCTAssertGreaterThan(withTrial, 50)
        XCTAssertGreaterThan(weeklyProductsSeen, 200, "the generator did try day- and week-based plans")
    }

    /// A product whose customer would pay a reduced introductory price is never shown at the full price (and
    /// never shown with a made-up trial): the paywall states what is charged or nothing.
    func testAnEligibleCustomerIsNeverShownTermsTheStoreWouldNotApply() {
        var random = ReviewRandom(seed: 0x5EED_0004)
        for _ in 0..<3_000 {
            var product = randomProduct(&random)
            product.productID = random.pick(proIDs)
            guard case .success(let offer) = OfferCatalog.offer(from: product) else { continue }
            if product.isEligibleForIntroductoryOffer, let introductory = product.introductoryOffer {
                XCTAssertEqual(introductory.paymentMode, .freeTrial, "a reduced price was accepted: \(product)")
                XCTAssertNotNil(offer.trial)
            } else {
                XCTAssertNil(offer.trial, "a trial was shown to a customer who would not get one: \(product)")
            }
        }
    }
}
