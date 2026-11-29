import Core
import XCTest
@testable import Entitlements

/// Checks `StaticEntitlementProvider` against a second, much simpler implementation of the same rules written
/// here in the test: long random sequences of purchases, approvals, restores and store outages are applied to
/// both, and they must agree after every step and about everything `updates` delivered.
final class StaticProviderModelTests: XCTestCase {
    private static let now = CivilDate.utcDate(year: 2027, month: 1, day: 31, hour: 8, minute: 30)
    private static let monthlyID = "app.formline.pro.monthly"
    private static let annualID = "app.formline.pro.annual"

    /// The reference model. Dates are worked out by hand for the fixed clock above.
    private struct Model {
        var state = EntitlementState.free
        var hasUsedTrial = false
        var pendingProductID: String?
        var storeError: EntitlementError?
        var restoredState: EntitlementState?
        var script: [StaticEntitlementProvider.PurchaseStep] = []
        var published: [EntitlementState] = [.free]

        // 31 January 2027 08:30 UTC plus 7 days, 1 month (clamped to 28 February) and 1 year.
        static let trialEnd = CivilDate.utcDate(year: 2027, month: 2, day: 7, hour: 8, minute: 30)
        static let monthEnd = CivilDate.utcDate(year: 2027, month: 2, day: 28, hour: 8, minute: 30)
        static let yearEnd = CivilDate.utcDate(year: 2028, month: 1, day: 31, hour: 8, minute: 30)

        mutating func set(_ newState: EntitlementState) {
            state = newState
            if newState.isInTrial { hasUsedTrial = true }
            if published.last != newState { published.append(newState) }
        }

        mutating func grant(_ productID: String) {
            if productID == StaticProviderModelTests.annualID, !hasUsedTrial {
                set(EntitlementState(tier: .pro, productID: productID, expiresAt: Model.trialEnd, isInTrial: true, trialEndsAt: Model.trialEnd))
            } else {
                let end = productID == StaticProviderModelTests.annualID ? Model.yearEnd : Model.monthEnd
                set(EntitlementState(tier: .pro, productID: productID, expiresAt: end))
            }
        }
    }

    private enum Operation: CaseIterable {
        case buyMonthly, buyAnnual, buyUnknown, enqueueStep, restore, setRestored, setState, resolvePending
        case toggleStoreError, readOffers
    }

    func testTheProviderAgreesWithAReferenceModelOverRandomSessions() async throws {
        var random = ReviewRandom(seed: 0x57A7_1C00)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let steps: [StaticEntitlementProvider.PurchaseStep] = [.succeed, .pending, .cancel, .fail(.storeUnavailable), .fail(.verificationFailed),
                                                               .fail(.purchasesNotAllowed)]
        let otherStates: [EntitlementState] = [
            .free,
            .pro(productID: Self.monthlyID, expiresAt: Date(timeIntervalSince1970: 1_900_000_000)),
            .proTrial(productID: Self.annualID, trialEndsAt: Date(timeIntervalSince1970: 1_800_500_000)),
        ]
        var outcomes: [PurchaseOutcome: Int] = [:]
        var thrown = 0

        for session in 0..<60 {
            var provider: StaticEntitlementProvider? = StaticEntitlementProvider(clock: ManualDateProvider(Self.now), calendar: calendar)
            let stream = try XCTUnwrap(provider).updates
            var model = Model()

            for step in 0..<120 {
                let live = try XCTUnwrap(provider)
                let label = "session \(session) step \(step)"
                switch random.pick(Operation.allCases) {
                case .buyMonthly, .buyAnnual, .buyUnknown:
                    let productID = random.pick([Self.monthlyID, Self.annualID, Self.annualID, "app.formline.pro.weekly"])
                    var expectedOutcome: PurchaseOutcome?
                    var expectedError: EntitlementError?
                    if productID == "app.formline.pro.weekly" {
                        expectedError = .productUnavailable(productID: productID)
                    } else {
                        switch model.script.isEmpty ? .succeed : model.script.removeFirst() {
                        case .succeed:
                            model.grant(productID)
                            expectedOutcome = .purchased
                        case .pending:
                            model.pendingProductID = productID
                            expectedOutcome = .pending
                        case .cancel:
                            expectedOutcome = .cancelled
                        case .fail(let error):
                            expectedError = error
                        }
                    }
                    do {
                        let outcome = try await live.purchase(productID: productID)
                        XCTAssertEqual(outcome, expectedOutcome, label)
                        outcomes[outcome, default: 0] += 1
                    } catch {
                        XCTAssertEqual(error as? EntitlementError, expectedError, label)
                        thrown += 1
                    }
                case .enqueueStep:
                    let next = random.pick(steps)
                    model.script.append(next)
                    await live.enqueue(next)
                case .restore:
                    if let storeError = model.storeError {
                        do {
                            _ = try await live.restore()
                            XCTFail("restore should have thrown: \(label)")
                        } catch {
                            XCTAssertEqual(error as? EntitlementError, storeError, label)
                        }
                    } else {
                        if let restored = model.restoredState { model.set(restored) }
                        let returned = try await live.restore()
                        XCTAssertEqual(returned, model.state, label)
                    }
                case .setRestored:
                    model.restoredState = random.chance(1, in: 3) ? nil : random.pick(otherStates)
                    await live.setRestoredState(model.restoredState)
                case .setState:
                    let next = random.pick(otherStates)
                    model.set(next)
                    await live.setState(next)
                case .resolvePending:
                    let approved = random.chance(1, in: 2)
                    if let pending = model.pendingProductID {
                        model.pendingProductID = nil
                        if approved { model.grant(pending) }
                    }
                    await live.resolvePendingPurchase(approved: approved)
                case .toggleStoreError:
                    model.storeError = model.storeError == nil ? .storeUnavailable : nil
                    await live.setStoreError(model.storeError)
                case .readOffers:
                    break
                }

                // After every step: same state, and the offers advertise a trial only while one is still to be had.
                let state = await live.currentState()
                XCTAssertEqual(state, model.state, label)
                if model.storeError == nil {
                    let offers = try await live.offers()
                    XCTAssertEqual(offers.map(\.productID), [Self.monthlyID, Self.annualID], label)
                    XCTAssertEqual(offers.map { $0.trial != nil }, [false, !model.hasUsedTrial], label)
                } else {
                    do {
                        _ = try await live.offers()
                        XCTFail("offers should have thrown: \(label)")
                    } catch {
                        XCTAssertEqual(error as? EntitlementError, model.storeError, label)
                    }
                }
            }

            // Everything `updates` delivered, from the first state to the end of the provider's life.
            provider = nil
            let delivered = await drain(stream)
            XCTAssertEqual(delivered, model.published, "session \(session)")
            for (previous, next) in zip(delivered, delivered.dropFirst()) {
                XCTAssertNotEqual(previous, next, "a state is never delivered twice in a row")
            }
        }
        // The walk exercised every outcome.
        XCTAssertGreaterThan(outcomes[.purchased, default: 0], 100)
        XCTAssertGreaterThan(outcomes[.pending, default: 0], 30)
        XCTAssertGreaterThan(outcomes[.cancelled, default: 0], 30)
        XCTAssertGreaterThan(thrown, 100)
    }

    /// The trial end the provider reports is the date the disclosure promised for a purchase made at that moment.
    func testTheTrialEndsWhenTheDisclosureSaidItWould() async throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Berlin") ?? TimeZone(secondsFromGMT: 3_600))
        // Just after midnight in the week the clocks go back (28 October 2027, 00:30 in Berlin = 22:30 UTC).
        let now = CivilDate.utcDate(year: 2027, month: 10, day: 27, hour: 22, minute: 30)
        let provider = StaticEntitlementProvider(clock: ManualDateProvider(now), calendar: calendar)
        let offers = try await provider.offers()
        let annual = try XCTUnwrap(offers.last)
        let disclosure = PaywallDisclosure.make(offer: annual, now: now, calendar: calendar, locale: Locale(identifier: "en_GB"))
        _ = try await provider.purchase(productID: annual.productID)
        let state = await provider.currentState()
        XCTAssertTrue(state.isInTrial)
        XCTAssertEqual(state.trialEndsAt, disclosure.trialEndDate)
        XCTAssertEqual(state.trialEndsAt, now.addingTimeInterval(7 * 86_400))
    }
}
