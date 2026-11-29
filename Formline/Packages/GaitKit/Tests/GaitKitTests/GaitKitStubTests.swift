import XCTest
@testable import GaitKit

/// Scaffold placeholder test; the GaitKit task replaces it with the real suite.
final class GaitKitStubTests: XCTestCase {
    func testPackageIsStillTheScaffoldStub() {
        XCTAssertTrue(GaitKitModule.isStub)
    }
}
