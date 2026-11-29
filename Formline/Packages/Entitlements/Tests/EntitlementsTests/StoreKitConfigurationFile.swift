import Foundation
import XCTest
@testable import Entitlements

/// Test-only reader for `Formline/Resources/Formline.storekit` (an Xcode StoreKit configuration file, JSON).
/// It reads only the keys the tests need and is deliberately tolerant about everything else in the file.
struct StoreKitConfigurationFile {
    struct Subscription {
        var productID: String
        var type: String
        var recurringPeriod: String
        var displayPrice: String
        var groupID: String
        var internalID: String
        var groupNumber: Int
        /// `nil` when the plan has no introductory offer. Formats up to 4 write one `introductoryOffer` object
        /// (or `null`); format 5 writes an `introductoryOffers` array.
        var introductoryOffer: [String: Any]?
        var discountOfferCount: Int
        var localizations: [[String: Any]]

        var displayNames: [String] { localizations.compactMap { $0["displayName"] as? String } }
        var descriptions: [String] { localizations.compactMap { $0["description"] as? String } }
    }

    struct Group {
        var id: String
        var name: String
        var subscriptions: [Subscription]
    }

    var url: URL
    var rawText: String
    var root: [String: Any]
    var groups: [Group]

    var versionMajor: Int? { (root["version"] as? [String: Any])?["major"] as? Int }
    var subscriptions: [Subscription] { groups.flatMap(\.subscriptions) }

    /// Product identifiers anywhere in the file: one-time products, non-renewing and auto-renewing subscriptions.
    var allProductIDs: [String] {
        let oneTime = (root["products"] as? [[String: Any]] ?? []).compactMap { $0["productID"] as? String }
        let nonRenewing = (root["nonRenewingSubscriptions"] as? [[String: Any]] ?? []).compactMap { $0["productID"] as? String }
        return oneTime + nonRenewing + subscriptions.map(\.productID)
    }

    /// `Formline/Resources/Formline.storekit`, found by walking up from this source file.
    static func locate(from filePath: String = #filePath) throws -> URL {
        var directory = URL(fileURLWithPath: filePath).deletingLastPathComponent()
        for _ in 0..<12 {
            let candidate = directory.appendingPathComponent("Resources/Formline.storekit")
            if FileManager.default.fileExists(atPath: candidate.path) { return candidate }
            directory = directory.deletingLastPathComponent()
        }
        throw XCTSkip("Formline.storekit not found above \(filePath); the package was moved out of the repository")
    }

    static func load() throws -> StoreKitConfigurationFile {
        let url = try locate()
        let data = try Data(contentsOf: url)
        let rawText = try XCTUnwrap(String(data: data, encoding: .utf8), "the file must be UTF-8 text")
        let root = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any], "the file must be a JSON object")
        let rawGroups = try XCTUnwrap(root["subscriptionGroups"] as? [[String: Any]], "subscriptionGroups must be an array")
        let groups = try rawGroups.map { group in
            Group(
                id: try XCTUnwrap(group["id"] as? String),
                name: try XCTUnwrap(group["name"] as? String),
                subscriptions: try XCTUnwrap(group["subscriptions"] as? [[String: Any]]).map(subscription)
            )
        }
        return StoreKitConfigurationFile(url: url, rawText: rawText, root: root, groups: groups)
    }

    private static func subscription(_ json: [String: Any]) throws -> Subscription {
        let discountKeys = ["adHocOffers", "codeOffers", "winbackOffers"]
        return Subscription(
            productID: try XCTUnwrap(json["productID"] as? String),
            type: try XCTUnwrap(json["type"] as? String),
            recurringPeriod: try XCTUnwrap(json["recurringSubscriptionPeriod"] as? String),
            displayPrice: try XCTUnwrap(json["displayPrice"] as? String),
            groupID: try XCTUnwrap(json["subscriptionGroupID"] as? String),
            internalID: try XCTUnwrap(json["internalID"] as? String),
            groupNumber: try XCTUnwrap(json["groupNumber"] as? Int),
            introductoryOffer: (json["introductoryOffer"] as? [String: Any])
                ?? (json["introductoryOffers"] as? [[String: Any]])?.first,
            discountOfferCount: discountKeys.reduce(0) { $0 + ((json[$1] as? [Any])?.count ?? 0) },
            localizations: json["localizations"] as? [[String: Any]] ?? []
        )
    }
}
