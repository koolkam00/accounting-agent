#if canImport(UIKit) && os(iOS)
import UIKit
import XCTest
@testable import DesignSystem

/// A status is carried by its label and its symbol, so a misspelt symbol name would silently drop half of it.
/// Looks every name up in the SF Symbols catalogue of the system the tests run on; nothing is rendered.
@MainActor
final class SymbolAvailabilityTests: XCTestCase {
    func testEveryIconNameIsAnSFSymbolOnThisSystem() {
        XCTAssertFalse(IconName.all.isEmpty)
        for name in IconName.all {
            XCTAssertNotNil(UIImage(systemName: name), "\(name) is not an SF Symbol on this system")
        }
    }
}
#endif
