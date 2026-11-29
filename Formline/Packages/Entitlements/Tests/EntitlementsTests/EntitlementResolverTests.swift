import XCTest
@testable import Entitlements

/// Task rule: "unverified transactions never grant Pro."
final class EntitlementResolverTests: XCTestCase {
    private let monthlyID = ProProduct.monthly.productID
    private let annualID = ProProduct.annual.productID
    private let soon = Date(timeIntervalSince1970: 1_800_000_000)
    private let later = Date(timeIntervalSince1970: 1_830_000_000)

    private func transaction(_ id: String, verified: Bool = true, expires: Date? = nil, revoked: Date? = nil,
                             upgraded: Bool = false, trial: Bool = false) -> StoreTransactionDescription {
        StoreTransactionDescription(productID: id, isVerified: verified, expiresAt: expires, revokedAt: revoked,
                                    isUpgraded: upgraded, isFreeTrial: trial)
    }

    func testNoTransactionsMeansFree() {
        XCTAssertEqual(EntitlementResolver.state(from: []), .free)
    }

    func testAVerifiedSubscriptionGrantsPro() {
        let state = EntitlementResolver.state(from: [transaction(annualID, expires: later)])
        XCTAssertEqual(state, .pro(productID: annualID, expiresAt: later))
        XCTAssertFalse(state.isInTrial)
        XCTAssertNil(state.trialEndsAt)
    }

    /// "unverified transactions never grant Pro"
    func testAnUnverifiedTransactionNeverGrantsPro() {
        let unverified = transaction(annualID, verified: false, expires: later)
        XCTAssertFalse(EntitlementResolver.grantsPro(unverified))
        XCTAssertEqual(EntitlementResolver.state(from: [unverified]), .free)
        XCTAssertEqual(EntitlementResolver.state(from: [unverified, transaction(monthlyID, verified: false, expires: soon, trial: true)]), .free)

        // Whatever else is set, an unverified transaction stays worthless.
        for upgraded in [false, true] {
            for trial in [false, true] {
                for revoked in [nil, soon] {
                    for id in [monthlyID, annualID, "app.formline.pro.weekly"] {
                        let candidate = transaction(id, verified: false, expires: later, revoked: revoked, upgraded: upgraded, trial: trial)
                        XCTAssertEqual(EntitlementResolver.state(from: [candidate]), .free)
                    }
                }
            }
        }
    }

    func testAnUnverifiedTransactionDoesNotDisplaceAVerifiedOne() {
        let state = EntitlementResolver.state(from: [
            transaction(annualID, verified: false, expires: later),
            transaction(monthlyID, expires: soon),
        ])
        XCTAssertEqual(state, .pro(productID: monthlyID, expiresAt: soon))
    }

    func testRefundedOrRevokedTransactionsDoNotGrantPro() {
        XCTAssertEqual(EntitlementResolver.state(from: [transaction(annualID, expires: later, revoked: soon)]), .free)
    }

    func testUpgradedTransactionsDoNotGrantPro() {
        XCTAssertEqual(EntitlementResolver.state(from: [transaction(monthlyID, expires: soon, upgraded: true)]), .free)
        let state = EntitlementResolver.state(from: [
            transaction(monthlyID, expires: later, upgraded: true),
            transaction(annualID, expires: soon),
        ])
        XCTAssertEqual(state.productID, annualID)
    }

    func testOtherProductsDoNotGrantPro() {
        for id in ["app.formline.pro.weekly", "app.formline.lifetime", "", "APP.FORMLINE.PRO.ANNUAL"] {
            XCTAssertEqual(EntitlementResolver.state(from: [transaction(id, expires: later)]), .free, id)
        }
    }

    func testAFreeTrialIsProAndCarriesItsEndDate() {
        let state = EntitlementResolver.state(from: [transaction(annualID, expires: soon, trial: true)])
        XCTAssertEqual(state, .proTrial(productID: annualID, trialEndsAt: soon))
        XCTAssertEqual(state.tier, .pro)
        XCTAssertTrue(state.isInTrial)
        XCTAssertEqual(state.trialEndsAt, soon)
        XCTAssertEqual(state.expiresAt, soon)
    }

    func testTheSubscriptionThatExpiresLastWinsWhateverTheOrder() {
        let monthly = transaction(monthlyID, expires: soon)
        let annual = transaction(annualID, expires: later)
        XCTAssertEqual(EntitlementResolver.state(from: [monthly, annual]).productID, annualID)
        XCTAssertEqual(EntitlementResolver.state(from: [annual, monthly]).productID, annualID)

        // Same expiry: still one deterministic answer.
        let tieA = transaction(monthlyID, expires: soon)
        let tieB = transaction(annualID, expires: soon)
        XCTAssertEqual(EntitlementResolver.state(from: [tieA, tieB]), EntitlementResolver.state(from: [tieB, tieA]))

        // A dated entitlement beats one with no expiry date.
        let undated = transaction(monthlyID)
        XCTAssertEqual(EntitlementResolver.state(from: [undated, annual]).productID, annualID)
        XCTAssertEqual(EntitlementResolver.state(from: [undated]), .pro(productID: monthlyID, expiresAt: nil))
    }

    /// The store keeps an entitlement current through a billing grace period, when its expiry date has passed.
    /// The resolver is given CURRENT entitlements and must not second-guess them with a clock.
    func testAnExpiryDateInThePastStillGrantsProForACurrentEntitlement() {
        let longAgo = Date(timeIntervalSince1970: 0)
        XCTAssertEqual(EntitlementResolver.state(from: [transaction(annualID, expires: longAgo)]).tier, .pro)
    }
}

final class EntitlementStateTests: XCTestCase {
    private let date = Date(timeIntervalSince1970: 1_800_000_000)
    private let other = Date(timeIntervalSince1970: 1_800_600_000)

    func testFreeStateCarriesNothingElse() {
        let state = EntitlementState(tier: .free, productID: "app.formline.pro.annual", expiresAt: date, isInTrial: true, trialEndsAt: date)
        XCTAssertEqual(state, .free)
        XCTAssertNil(state.productID)
        XCTAssertNil(state.expiresAt)
        XCTAssertFalse(state.isInTrial)
        XCTAssertNil(state.trialEndsAt)
        XCTAssertFalse(state.isPro)
    }

    func testTrialEndIsOnlyKeptDuringATrial() {
        let paid = EntitlementState(tier: .pro, productID: "p", expiresAt: date, isInTrial: false, trialEndsAt: other)
        XCTAssertNil(paid.trialEndsAt)
        XCTAssertEqual(paid, .pro(productID: "p", expiresAt: date))
        XCTAssertTrue(paid.isPro)

        let trial = EntitlementState(tier: .pro, productID: "p", expiresAt: date, isInTrial: true)
        XCTAssertEqual(trial.trialEndsAt, date, "a trial ends when its period does")
        XCTAssertEqual(trial, .proTrial(productID: "p", trialEndsAt: date))

        let explicit = EntitlementState(tier: .pro, productID: "p", expiresAt: date, isInTrial: true, trialEndsAt: other)
        XCTAssertEqual(explicit.trialEndsAt, other)
    }
}
