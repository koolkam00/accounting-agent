import Foundation
import XCTest

/// `StoreKitEntitlementProvider` is not compiled on Linux, so nothing here can run it. These tests read its
/// source and hold it to the rules it must keep (contract A.7: adapters are thin and make no decisions; task
/// rule: unverified transactions never grant Pro and are never finished). They complement `SourceRulesTests`.
///
/// They are textual on purpose: a refactor of the adapter that trips one of them should be read by a person.
final class AdapterSourceTests: XCTestCase {
    private func adapter() throws -> String {
        let file = try XCTUnwrap(try ReviewPaths.packageSources().first { $0.path == "StoreKit/StoreKitEntitlementProvider.swift" })
        // Code only: comments may talk about anything.
        return file.text.components(separatedBy: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
    }

    /// The text of the function or initialiser whose declaration contains `signature`, up to the closing brace
    /// at member indentation.
    private func body(of signature: String, in text: String) throws -> String {
        let start = try XCTUnwrap(text.range(of: signature), "no \(signature)")
        let rest = text[start.lowerBound...]
        let end = try XCTUnwrap(rest.range(of: "\n    }\n"), "no end of \(signature)")
        return String(rest[..<end.upperBound])
    }

    private func count(_ needle: String, in text: String) -> Int {
        text.components(separatedBy: needle).count - 1
    }

    /// "Unverified transactions … are never finished": the only things finished are the broadcaster and a
    /// transaction bound by a `.verified` match in the same function; the function that reads unverified
    /// entitlements finishes nothing.
    func testOnlyVerifiedTransactionsAreEverFinished() throws {
        let text = try adapter()
        let regex = try NSRegularExpression(pattern: #"(\w+)\.finish\(\)"#)
        let receivers = regex.matches(in: text, range: NSRange(text.startIndex..<text.endIndex, in: text)).compactMap { match in
            Range(match.range(at: 1), in: text).map { String(text[$0]) }
        }
        XCTAssertEqual(receivers.sorted(), ["broadcaster", "transaction", "transaction"])

        let refresh = try body(of: "private static func refresh(", in: text)
        XCTAssertTrue(refresh.contains("case .unverified(let transaction, _) = result"))
        XCTAssertTrue(refresh.contains("describe(transaction, isVerified: false)"))
        XCTAssertFalse(refresh.contains(".finish("), "the entitlement read must not finish anything")

        for signature in ["public init() {", "public func purchase(productID: String)"] {
            let function = try body(of: signature, in: text)
            XCTAssertEqual(count("transaction.finish()", in: function), 1, signature)
            let verified = try XCTUnwrap(function.range(of: ".verified(let transaction)"), signature)
            let finish = try XCTUnwrap(function.range(of: "transaction.finish()"), signature)
            XCTAssertLessThan(verified.lowerBound, finish.lowerBound, "\(signature): finish comes after the verified match")
            XCTAssertFalse(function.contains(".unverified(let"), "\(signature) must not bind an unverified transaction")
        }
        // A purchase whose result is unverified unlocks nothing: it throws before any state is published.
        let purchase = try body(of: "public func purchase(productID: String)", in: text)
        let thrown = try XCTUnwrap(purchase.range(of: "throw EntitlementError.verificationFailed"))
        let published = try XCTUnwrap(purchase.range(of: "Self.refresh(publishingTo: broadcaster, including: purchased)"))
        XCTAssertLessThan(thrown.lowerBound, published.lowerBound)
    }

    /// Contract A.7: "adapters … contain no decisions". The adapter never builds an `EntitlementState` or an
    /// offer itself; states come only from `EntitlementResolver`, offers only from `OfferCatalog`.
    func testEveryDecisionIsLeftToThePureRules() throws {
        let text = try adapter()
        for banned in ["EntitlementState(", ".pro(productID", ".proTrial(", "EntitlementState.free", "SubscriptionOffer(",
                       "TrialTerms(", "PlanPeriod(", "Tier.", "isPro", "expirationDate <", "expirationDate >", "PaywallPolicy", "UserDefaults"] {
            XCTAssertFalse(text.contains(banned), "the adapter contains \(banned)")
        }
        XCTAssertEqual(count(".free", in: text), count(".freeTrial", in: text), "the adapter never names the free tier")
        XCTAssertEqual(count("EntitlementResolver.state(from: transactions)", in: text), 1)
        XCTAssertEqual(count("OfferCatalog.paywallOffers(from: descriptions)", in: text), 1)
        // The purchased transaction is described as verified only inside the `.verified` branch.
        XCTAssertEqual(count("isVerified: true", in: text), 2)
        XCTAssertEqual(count("isVerified: false", in: text), 1)
    }

    /// Only a product that `OfferCatalog` accepted can reach the purchase sheet, and it is looked up by the
    /// identifier the caller passed.
    func testOnlyProductsThatBecameOffersCanBeBought() throws {
        let text = try adapter()
        XCTAssertEqual(count(".purchase(", in: text), 1)
        let purchase = try body(of: "public func purchase(productID: String)", in: text)
        let lookup = try XCTUnwrap(purchase.range(of: "guard let product = purchasable[productID] else {"))
        let refused = try XCTUnwrap(purchase.range(of: "throw EntitlementError.productUnavailable(productID: productID)"))
        let sheet = try XCTUnwrap(purchase.range(of: "try await product.purchase()"))
        XCTAssertLessThan(lookup.lowerBound, refused.lowerBound)
        XCTAssertLessThan(refused.lowerBound, sheet.lowerBound)

        let offers = try body(of: "public func offers() async throws", in: text)
        XCTAssertTrue(offers.contains("StoreKit.Product.products(for: ProProduct.allProductIDs)"), "only the two Formline products are requested")
        XCTAssertTrue(offers.contains("for product in products where offers.contains(where: { $0.productID == product.id }) {"))
        XCTAssertEqual(count("purchasable = ", in: text), 1, "the purchasable set is replaced in one place only")
        XCTAssertEqual(count("purchasable[", in: text), 2, "and only read by purchase")
    }

    /// The initialiser and the listeners show no interface: the purchase sheet and the App Store sign-in prompt
    /// (`AppStore.sync()`) can only come from `purchase` and `restore`, which the paywall calls.
    func testNothingIsShownToTheRunnerOutsidePurchaseAndRestore() throws {
        let text = try adapter()
        XCTAssertEqual(count("AppStore.sync()", in: text), 1)
        XCTAssertTrue(try body(of: "public func restore() async throws", in: text).contains("try await AppStore.sync()"))
        let initialiser = try body(of: "public init() {", in: text)
        for banned in [".purchase(", "AppStore.sync", "products(for:", "showManageSubscriptions", "requestReview", "presentCodeRedemptionSheet"] {
            XCTAssertFalse(initialiser.contains(banned), "init contains \(banned)")
            if banned != ".purchase(" && banned != "AppStore.sync" && banned != "products(for:" {
                XCTAssertFalse(text.contains(banned), "the adapter contains \(banned)")
            }
        }
        XCTAssertFalse(try body(of: "public func currentState() async", in: text).contains("AppStore.sync"))
    }

    /// Both listeners start in the initialiser, neither keeps the provider alive, and all tasks are cancelled
    /// when it goes away.
    func testListenersStartAtCreationWithoutCapturingTheProvider() throws {
        let text = try adapter()
        let initialiser = try body(of: "public init() {", in: text)
        XCTAssertTrue(initialiser.contains("for await update in StoreKit.Transaction.updates {"))
        XCTAssertTrue(initialiser.contains("for await _ in StoreKit.Product.SubscriptionInfo.Status.updates {"))
        XCTAssertEqual(count("StoreKitEntitlementProvider.refresh(publishingTo: broadcaster)", in: initialiser), 3)
        XCTAssertEqual(count("self", in: initialiser), 1, "only `self.broadcaster = broadcaster`")
        XCTAssertTrue(initialiser.contains("self.broadcaster = broadcaster"))
        XCTAssertEqual(count("Task", in: initialiser), 3)

        let deinitialiser = try body(of: "deinit {", in: text)
        for cleanup in ["transactionListener.cancel()", "statusListener.cancel()", "initialLoad.cancel()", "broadcaster.finish()"] {
            XCTAssertTrue(deinitialiser.contains(cleanup), cleanup)
        }
    }

    /// StoreKit types are always written with their module name, so the package's own `SubscriptionOffer` (and
    /// StoreKit's top-level `SubscriptionPeriod` alias) can never be picked by mistake.
    func testStoreKitTypesAreAlwaysModuleQualified() throws {
        let text = try adapter()
        for name in ["Product", "Transaction"] {
            let regex = try NSRegularExpression(pattern: "(?<![.\\w])\(name)\\b(?!s\\b)")
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            let unqualified = regex.matches(in: text, range: range).compactMap { match in
                Range(match.range, in: text).map { lineContaining($0, in: text) }
            }
            XCTAssertEqual(unqualified, [], "unqualified \(name)")
        }
        XCTAssertFalse(text.contains(" SubscriptionPeriod"), "use StoreKit.Product.SubscriptionPeriod")
        XCTAssertTrue(text.contains("StoreKit.Product.SubscriptionPeriod"))
        XCTAssertTrue(text.contains("StoreKit.Product.SubscriptionOffer.PaymentMode"))
    }

    private func lineContaining(_ range: Range<String.Index>, in text: String) -> String {
        let lineRange = text.lineRange(for: range)
        return text[lineRange].trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
