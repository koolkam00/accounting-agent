import XCTest
@testable import AnalysisKit

/// Scaffold placeholder test; the AnalysisKit task replaces it with the real suite.
final class AnalysisKitStubTests: XCTestCase {
    func testPackageIsStillTheScaffoldStub() {
        XCTAssertTrue(AnalysisKitModule.isStub)
    }
}
