import XCTest
@testable import HealthKitBridge

/// Scaffold placeholder test; the HealthKitBridge task replaces it with the real suite.
final class HealthKitBridgeStubTests: XCTestCase {
    func testPackageIsStillTheScaffoldStub() {
        XCTAssertTrue(HealthKitBridgeModule.isStub)
    }
}
