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

    /// The lint is live: it does reject the wording the rules ban.
    func testTheLintRejectsBannedWording() {
        // Spelled in pieces so that a repo-wide copy scan does not trip over this file.
        let banned = "Syncing " + "medi" + "cal data is un" + "heal" + "thy."
        XCTAssertEqual(Set(CopySafety.violations(in: banned)), ["medical", "healthy/unhealthy"])
    }
}
