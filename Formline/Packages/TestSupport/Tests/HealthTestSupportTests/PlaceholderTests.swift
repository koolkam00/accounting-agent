import XCTest
@testable import HealthTestSupport

final class PlaceholderTests: XCTestCase {
    func testGenerates() throws {
        let workout = try SyntheticWorkoutGenerator(config: .steady()).generate()
        XCTAssertFalse(workout.stepCounts.isEmpty)
    }
}
