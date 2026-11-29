import XCTest

/// Launches the app the way every UI test does (`-FormlineSimulated YES`: no camera, no video, no Watch)
/// and checks that the placeholder root is on screen.
final class LaunchUITests: XCTestCase {
    private static let productPromise = "See how you run, know what's real, and watch it change."

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testLaunchInSimulatedModeShowsTheRootPlaceholder() {
        let app = XCUIApplication()
        app.launchArguments += ["-FormlineSimulated", "YES"]
        app.launch()

        let root = app.descendants(matching: .any).matching(identifier: "root.placeholder").firstMatch
        XCTAssertTrue(root.waitForExistence(timeout: 30), "the root placeholder should be visible after launch")

        let promise = app.staticTexts
            .matching(NSPredicate(format: "label == %@", Self.productPromise))
            .firstMatch
        XCTAssertTrue(promise.waitForExistence(timeout: 10), "the product promise should be shown")

        let simulatedNotice = app.descendants(matching: .any).matching(identifier: "root.runtimeMode").firstMatch
        XCTAssertTrue(simulatedNotice.waitForExistence(timeout: 10), "simulated mode should be labelled on screen")
    }
}
