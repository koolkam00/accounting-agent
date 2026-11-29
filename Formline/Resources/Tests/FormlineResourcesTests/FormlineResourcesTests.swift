import XCTest
@testable import FormlineResources

final class FormlineResourcesTests: XCTestCase {
    func testEveryDataFileIsPresentAndValidJSON() throws {
        for file in FormlineResources.File.allCases {
            let data = try FormlineResources.data(for: file)
            XCTAssertNoThrow(try JSONSerialization.jsonObject(with: data), "\(file.rawValue).json must be valid JSON")
        }
    }

    func testEveryFixtureIsValidJSON() throws {
        let names = FormlineResources.fixtureNames()
        XCTAssertFalse(names.isEmpty)
        for name in names {
            let data = try FormlineResources.fixtureData(named: name)
            XCTAssertNoThrow(try JSONSerialization.jsonObject(with: data), "Fixtures/\(name).json must be valid JSON")
        }
    }

    func testMissingFixtureThrows() {
        XCTAssertThrowsError(try FormlineResources.fixtureData(named: "does-not-exist"))
    }
}
