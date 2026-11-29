import Core
import XCTest
@testable import Sync

/// Contract A.11 copy rules: user-facing strings are linted with `CopySafety.violations(in:)`.
final class SyncCopyTests: XCTestCase {
    func testEveryExplanationPassesTheCopyLint() {
        for reason in SyncBlockReason.allCases {
            XCTAssertEqual(CopySafety.violations(in: reason.explanation), [], reason.rawValue)
        }
    }

    func testEveryExplanationIsAFullSentenceAndSaysTheDataStaysOnTheDevice() {
        for reason in SyncBlockReason.allCases {
            let text = reason.explanation
            XCTAssertTrue(text.hasSuffix("."), reason.rawValue)
            XCTAssertEqual(text, text.trimmingCharacters(in: .whitespacesAndNewlines), reason.rawValue)
            XCTAssertNotNil(text.range(of: "on this device"), reason.rawValue)
            XCTAssertGreaterThan(text.count, 20, reason.rawValue)
        }
        XCTAssertEqual(Set(SyncBlockReason.allCases.map(\.explanation)).count, SyncBlockReason.allCases.count, "each reason has its own wording")
    }

    /// Each sentence is about its own reason. Two sentences swapped would still pass the lint, and would tell
    /// the runner the wrong thing about why their data stays put.
    func testEachExplanationIsAboutItsOwnReasonAndNoOther() {
        let phrases: [SyncBlockReason: [String]] = [
            .healthKitDerived: ["Apple Health", "Apple Watch"],
            .painJournal: ["pain journal"],
            .bodyMeasurements: ["height", "leg length"],
            .personalHealthInformation: ["health information"],
            .iCloudSessionSyncOff: ["iCloud sync is off"],
        ]
        XCTAssertEqual(Set(phrases.keys), Set(SyncBlockReason.allCases), "a reason was added: say what its sentence must mention")
        for reason in SyncBlockReason.allCases {
            for (owner, ownersPhrases) in phrases {
                for phrase in ownersPhrases {
                    let mentions = reason.explanation.range(of: phrase) != nil
                    XCTAssertEqual(mentions, owner == reason, "\(reason.rawValue) and the phrase \"\(phrase)\"")
                }
            }
        }
    }

    /// A permanent reason must not read like a setting the runner could change: only the flag reason speaks of
    /// sync at all.
    func testOnlyTheFlagReasonSpeaksOfSync() {
        for reason in SyncBlockReason.allCases where reason.isPermanent {
            for hint in ["sync", "iCloud", " off", "turn", "setting", "yet", "for now"] {
                XCTAssertNil(reason.explanation.range(of: hint, options: .caseInsensitive), "\(reason.rawValue) mentions \"\(hint)\"")
            }
        }
        let flagReasons = SyncBlockReason.allCases.filter { !$0.isPermanent }
        XCTAssertEqual(flagReasons, [.iCloudSessionSyncOff])
        for reason in flagReasons {
            XCTAssertNotNil(reason.explanation.range(of: "sync is off"), reason.rawValue)
        }
    }

    /// The lint is live: it does reject the wording the rules ban.
    func testTheLintRejectsBannedWording() {
        // Spelled in pieces so that a repo-wide copy scan does not trip over this file.
        let banned = "Syncing " + "medi" + "cal data is un" + "heal" + "thy."
        XCTAssertEqual(Set(CopySafety.violations(in: banned)), ["medical", "healthy/unhealthy"])
    }
}
