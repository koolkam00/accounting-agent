import XCTest
@testable import MetricsKit

/// Scaffold placeholder test; the MetricsKit task replaces it with the real suite.
final class MetricsKitStubTests: XCTestCase {
    func testPackageIsStillTheScaffoldStub() {
        XCTAssertTrue(MetricsKitModule.isStub)
    }
}
