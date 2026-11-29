import XCTest
@testable import CaptureKit

/// Scaffold placeholder test; the CaptureKit task replaces it with the real suite.
final class CaptureKitStubTests: XCTestCase {
    func testPackageIsStillTheScaffoldStub() {
        XCTAssertTrue(CaptureKitModule.isStub)
    }
}
