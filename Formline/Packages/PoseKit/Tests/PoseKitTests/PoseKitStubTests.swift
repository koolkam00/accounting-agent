import XCTest
@testable import PoseKit

/// Scaffold placeholder test; the PoseKit task replaces it with the real suite.
final class PoseKitStubTests: XCTestCase {
    func testPackageIsStillTheScaffoldStub() {
        XCTAssertTrue(PoseKitModule.isStub)
    }
}
