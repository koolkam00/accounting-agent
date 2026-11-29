import Core
import XCTest
@testable import Entitlements

final class StaticEntitlementProviderTests: XCTestCase {
    private let monthlyID = ProProduct.monthly.productID
    private let annualID = ProProduct.annual.productID

    /// A provider on a fixed clock: noon UTC on 28 December 2026.
    private func makeProvider(state: EntitlementState = .free,
                              script: StaticEntitlementProvider.Script = .init()) throws -> (StaticEntitlementProvider, Calendar, Date) {
        let calendar = try TestTime.calendar()
        let now = try TestTime.date(2026, 12, 28, in: calendar)
        let provider = StaticEntitlementProvider(state: state, script: script, clock: ManualDateProvider(now), calendar: calendar)
        return (provider, calendar, now)
    }

    // MARK: Defaults

    func testStartsFreeWithTheSimulatedCatalog() async throws {
        let (provider, _, _) = try makeProvider()
        let state = await provider.currentState()
        XCTAssertEqual(state, .free)
        let offers = try await provider.offers()
        XCTAssertEqual(offers, SubscriptionOffer.simulatedCatalog)
        XCTAssertEqual(offers.map(\.period), [.monthly, .annual], "no weekly plan")
        let attempts = await provider.purchaseAttempts
        XCTAssertEqual(attempts, [])
    }

    func testCanStartInAnyState() async throws {
        let pro = EntitlementState.pro(productID: monthlyID, expiresAt: nil)
        let (provider, _, _) = try makeProvider(state: pro)
        let state = await provider.currentState()
        XCTAssertEqual(state, pro)
        let first = await take(1, from: provider.updates)
        XCTAssertEqual(first, [pro])
    }

    func testWorksThroughTheProtocol() async throws {
        let (concrete, _, _) = try makeProvider()
        let provider: any EntitlementProviding = concrete
        let outcome = try await provider.purchase(productID: monthlyID)
        XCTAssertEqual(outcome, .purchased)
        let state = await provider.currentState()
        XCTAssertEqual(state.tier, .pro)
        let restored = try await provider.restore()
        XCTAssertEqual(restored, state)
        let offers = try await provider.offers()
        XCTAssertEqual(offers.count, 2)
    }

    // MARK: Purchases

    func testBuyingTheAnnualPlanStartsTheSevenDayTrial() async throws {
        let (provider, calendar, _) = try makeProvider()
        let outcome = try await provider.purchase(productID: annualID)
        XCTAssertEqual(outcome, .purchased)

        let state = await provider.currentState()
        XCTAssertEqual(state.tier, .pro)
        XCTAssertEqual(state.productID, annualID)
        XCTAssertTrue(state.isInTrial)
        let trialEnd = try XCTUnwrap(state.trialEndsAt)
        XCTAssertEqual(TestTime.parts(trialEnd, in: calendar), [2027, 1, 4, 12, 0], "7 days after 28 December 2026")
        XCTAssertEqual(state.expiresAt, trialEnd)
        XCTAssertTrue(EntitlementGate.isAvailable(.formDrift, state: state, flags: .defaults))
    }

    func testBuyingTheMonthlyPlanIsPaidAtOnceAndExpiresAMonthLater() async throws {
        let (provider, calendar, _) = try makeProvider()
        let outcome = try await provider.purchase(productID: monthlyID)
        XCTAssertEqual(outcome, .purchased)
        let state = await provider.currentState()
        XCTAssertEqual(state.productID, monthlyID)
        XCTAssertFalse(state.isInTrial)
        XCTAssertNil(state.trialEndsAt)
        XCTAssertEqual(TestTime.parts(try XCTUnwrap(state.expiresAt), in: calendar), [2027, 1, 28, 12, 0])
    }

    func testTheTrialIsGivenOnlyOnce() async throws {
        let (provider, calendar, _) = try makeProvider()
        _ = try await provider.purchase(productID: annualID)
        let offers = try await provider.offers()
        XCTAssertEqual(offers.map(\.trial), [nil, nil], "the trial is no longer advertised")
        XCTAssertEqual(offers.map(\.displayPrice), ["€5.99", "€39.99"])

        await provider.setState(.free)   // the trial was cancelled and ran out
        _ = try await provider.purchase(productID: annualID)
        let state = await provider.currentState()
        XCTAssertFalse(state.isInTrial)
        XCTAssertEqual(TestTime.parts(try XCTUnwrap(state.expiresAt), in: calendar), [2027, 12, 28, 12, 0], "a paid year")
    }

    func testAProviderThatStartsInATrialDoesNotOfferAnother() async throws {
        let trialEnd = try TestTime.date(2026, 12, 31, in: TestTime.calendar())
        let (provider, _, _) = try makeProvider(state: .proTrial(productID: annualID, trialEndsAt: trialEnd))
        let offers = try await provider.offers()
        XCTAssertEqual(offers.map(\.trial), [nil, nil])
    }

    func testCancelledPurchaseChangesNothing() async throws {
        let (provider, _, _) = try makeProvider(script: .init(purchases: [.cancel]))
        let outcome = try await provider.purchase(productID: annualID)
        XCTAssertEqual(outcome, .cancelled)
        let state = await provider.currentState()
        XCTAssertEqual(state, .free)
        let offers = try await provider.offers()
        XCTAssertEqual(offers, SubscriptionOffer.simulatedCatalog, "the trial is still available")
    }

    func testPendingPurchaseUnlocksNothingUntilApproved() async throws {
        let (provider, _, _) = try makeProvider(script: .init(purchases: [.pending]))
        let stream = provider.updates
        let outcome = try await provider.purchase(productID: monthlyID)
        XCTAssertEqual(outcome, .pending)
        let waiting = await provider.currentState()
        XCTAssertEqual(waiting, .free)

        await provider.resolvePendingPurchase(approved: true)
        let approved = await provider.currentState()
        XCTAssertEqual(approved.tier, .pro)
        XCTAssertEqual(approved.productID, monthlyID)

        // The approval reaches listeners, as an Ask to Buy approval does.
        let seen = await take(2, from: stream)
        XCTAssertEqual(seen, [.free, approved])

        // Nothing is pending any more.
        await provider.setState(.free)
        await provider.resolvePendingPurchase(approved: true)
        let after = await provider.currentState()
        XCTAssertEqual(after, .free)
    }

    func testDeclinedPendingPurchaseStaysFree() async throws {
        let (provider, _, _) = try makeProvider(script: .init(purchases: [.pending]))
        _ = try await provider.purchase(productID: annualID)
        await provider.resolvePendingPurchase(approved: false)
        let state = await provider.currentState()
        XCTAssertEqual(state, .free)
    }

    func testScriptedFailureThrowsAndChangesNothing() async throws {
        let (provider, _, _) = try makeProvider(script: .init(purchases: [.fail(.verificationFailed), .fail(.storeUnavailable)]))
        for expected in [EntitlementError.verificationFailed, .storeUnavailable] {
            do {
                _ = try await provider.purchase(productID: annualID)
                XCTFail("expected \(expected)")
            } catch let error as EntitlementError {
                XCTAssertEqual(error, expected)
            }
            let state = await provider.currentState()
            XCTAssertEqual(state, .free, "a failed purchase never unlocks Pro")
        }
    }

    func testUnknownProductsCannotBeBought() async throws {
        let (provider, _, _) = try makeProvider()
        for id in ["app.formline.pro.weekly", "", "app.formline.pro"] {
            do {
                _ = try await provider.purchase(productID: id)
                XCTFail("\(id) must not be purchasable")
            } catch let error as EntitlementError {
                XCTAssertEqual(error, .productUnavailable(productID: id))
            }
        }
        let state = await provider.currentState()
        XCTAssertEqual(state, .free)
        let attempts = await provider.purchaseAttempts
        XCTAssertEqual(attempts, ["app.formline.pro.weekly", "", "app.formline.pro"])
    }

    func testScriptStepsRunInOrderThenEveryPurchaseSucceeds() async throws {
        let (provider, _, _) = try makeProvider(script: .init(purchases: [.cancel, .pending]))
        await provider.enqueue(.cancel)
        var outcomes: [PurchaseOutcome] = []
        for _ in 0..<5 {
            outcomes.append(try await provider.purchase(productID: monthlyID))
        }
        XCTAssertEqual(outcomes, [.cancelled, .pending, .cancelled, .purchased, .purchased])
        let attempts = await provider.purchaseAttempts
        XCTAssertEqual(attempts.count, 5)
    }

    // MARK: Restore

    func testRestoreFindsWhatTheScriptSaysTheStoreHolds() async throws {
        let restoredState = EntitlementState.pro(productID: annualID, expiresAt: nil)
        let (provider, _, _) = try makeProvider(script: .init(restoredState: restoredState))
        let result = try await provider.restore()
        XCTAssertEqual(result, restoredState)
        let state = await provider.currentState()
        XCTAssertEqual(state, restoredState)
        let count = await provider.restoreCount
        XCTAssertEqual(count, 1)
    }

    func testRestoreWithNothingToRestoreKeepsTheCurrentState() async throws {
        let (provider, _, _) = try makeProvider()
        let result = try await provider.restore()
        XCTAssertEqual(result, .free)

        await provider.setRestoredState(.pro(productID: monthlyID, expiresAt: nil))
        let second = try await provider.restore()
        XCTAssertEqual(second.productID, monthlyID)
        let count = await provider.restoreCount
        XCTAssertEqual(count, 2)
    }

    func testStoreErrorMakesOffersAndRestoreThrow() async throws {
        let (provider, _, _) = try makeProvider(script: .init(storeError: .storeUnavailable))
        do {
            _ = try await provider.offers()
            XCTFail("offers() should throw")
        } catch let error as EntitlementError {
            XCTAssertEqual(error, .storeUnavailable)
        }
        do {
            _ = try await provider.restore()
            XCTFail("restore() should throw")
        } catch let error as EntitlementError {
            XCTAssertEqual(error, .storeUnavailable)
        }
        await provider.setStoreError(nil)
        let offers = try await provider.offers()
        XCTAssertEqual(offers.count, 2)
    }

    // MARK: Updates

    func testUpdatesStartWithTheCurrentStateThenFollowEveryChange() async throws {
        var provider: StaticEntitlementProvider? = try makeProvider().0
        let stream = try XCTUnwrap(provider).updates
        _ = try await provider?.purchase(productID: annualID)
        let maybeTrial = await provider?.currentState()
        let trial = try XCTUnwrap(maybeTrial)
        await provider?.setState(.free)
        _ = try await provider?.purchase(productID: monthlyID)
        let maybePaid = await provider?.currentState()
        let paid = try XCTUnwrap(maybePaid)
        _ = try await provider?.restore()   // nothing new: not published again
        await provider?.setState(paid)      // same state: not published again

        provider = nil   // the provider goes away, so its streams finish
        let received = await drain(stream)
        XCTAssertEqual(received, [.free, trial, .free, paid])
        XCTAssertTrue(trial.isInTrial)
        XCTAssertFalse(paid.isInTrial)
    }

    func testEveryAccessToUpdatesIsItsOwnStream() async throws {
        var provider: StaticEntitlementProvider? = try makeProvider().0
        let first = try XCTUnwrap(provider).updates
        let second = try XCTUnwrap(provider).updates
        _ = try await provider?.purchase(productID: monthlyID)
        let maybePaid = await provider?.currentState()
        let paid = try XCTUnwrap(maybePaid)
        let late = try XCTUnwrap(provider).updates

        provider = nil
        let fromFirst = await drain(first)
        let fromSecond = await drain(second)
        let fromLate = await drain(late)
        XCTAssertEqual(fromFirst, [.free, paid])
        XCTAssertEqual(fromSecond, [.free, paid])
        XCTAssertEqual(fromLate, [paid], "a late subscriber starts from the latest state")
    }

    func testCancelledAndFailedPurchasesPublishNothing() async throws {
        var provider: StaticEntitlementProvider? = try makeProvider(script: .init(purchases: [.cancel, .fail(.storeUnavailable), .pending])).0
        let stream = try XCTUnwrap(provider).updates
        _ = try await provider?.purchase(productID: annualID)
        _ = try? await provider?.purchase(productID: annualID)
        _ = try await provider?.purchase(productID: annualID)
        provider = nil
        let received = await drain(stream)
        XCTAssertEqual(received, [.free])
    }
}
