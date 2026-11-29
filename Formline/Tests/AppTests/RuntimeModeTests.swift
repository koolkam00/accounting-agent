import XCTest
@testable import Formline

/// Contract B4: "`.simulated` is chosen when running in the Simulator, when no camera exists, or when
/// launched with `-FormlineSimulated YES` (UI tests)". Both code paths are compiled; only this choice differs.
final class RuntimeModeTests: XCTestCase {
    private let deviceEnvironment: [String: String] = ["HOME": "/var/mobile"]
    private let simulatorEnvironment: [String: String] = ["SIMULATOR_UDID": "4D3C2B1A-0000-4000-8000-000000000001"]

    // MARK: - The three B4 rules

    func testDeviceWithCameraAndNoOverrideIsDeviceMode() {
        XCTAssertEqual(
            RuntimeMode.detect(arguments: ["Formline"], environment: deviceEnvironment, hasCamera: true),
            .device
        )
    }

    func testSimulatedWhenRunningInTheSimulator() {
        // Even if a camera were reported, a Simulator process always gets simulated mode.
        XCTAssertEqual(
            RuntimeMode.detect(arguments: ["Formline"], environment: simulatorEnvironment, hasCamera: true),
            .simulated
        )
        XCTAssertEqual(
            RuntimeMode.detect(arguments: ["Formline"], environment: simulatorEnvironment, hasCamera: false),
            .simulated
        )
    }

    func testSimulatedWhenNoCameraExists() {
        XCTAssertEqual(
            RuntimeMode.detect(arguments: ["Formline"], environment: deviceEnvironment, hasCamera: false),
            .simulated
        )
    }

    func testSimulatedWhenLaunchedWithFormlineSimulatedYES() {
        XCTAssertEqual(
            RuntimeMode.detect(
                arguments: ["Formline", "-FormlineSimulated", "YES"],
                environment: deviceEnvironment,
                hasCamera: true
            ),
            .simulated
        )
    }

    // MARK: - Argument parsing details

    func testTruthySpellingsOfTheLaunchArgument() {
        for value in ["YES", "yes", "Yes", "TRUE", "true", "1", "on"] {
            XCTAssertEqual(
                RuntimeMode.detect(
                    arguments: ["Formline", "-FormlineSimulated", value],
                    environment: deviceEnvironment,
                    hasCamera: true
                ),
                .simulated,
                "-FormlineSimulated \(value) must select simulated mode"
            )
        }
    }

    func testBareFlagSelectsSimulatedMode() {
        XCTAssertTrue(RuntimeMode.requestsSimulation(arguments: ["Formline", "-FormlineSimulated"], environment: [:]))
        XCTAssertTrue(
            RuntimeMode.requestsSimulation(
                arguments: ["Formline", "-FormlineSimulated", "-AppleLanguages", "(en)"],
                environment: [:]
            )
        )
    }

    func testFalsyValueDoesNotForceSimulatedMode() {
        for value in ["NO", "no", "false", "0", "off", "maybe"] {
            XCTAssertEqual(
                RuntimeMode.detect(
                    arguments: ["Formline", "-FormlineSimulated", value],
                    environment: deviceEnvironment,
                    hasCamera: true
                ),
                .device,
                "-FormlineSimulated \(value) must leave a camera-equipped device in device mode"
            )
        }
    }

    func testExplicitNoCannotForceDeviceModeWithoutACamera() {
        XCTAssertEqual(
            RuntimeMode.detect(
                arguments: ["Formline", "-FormlineSimulated", "NO"],
                environment: deviceEnvironment,
                hasCamera: false
            ),
            .simulated
        )
        XCTAssertEqual(
            RuntimeMode.detect(
                arguments: ["Formline", "-FormlineSimulated", "NO"],
                environment: simulatorEnvironment,
                hasCamera: true
            ),
            .simulated
        )
    }

    func testLastOccurrenceOfTheFlagWins() {
        XCTAssertFalse(
            RuntimeMode.requestsSimulation(
                arguments: ["Formline", "-FormlineSimulated", "YES", "-FormlineSimulated", "NO"],
                environment: [:]
            )
        )
        XCTAssertTrue(
            RuntimeMode.requestsSimulation(
                arguments: ["Formline", "-FormlineSimulated", "NO", "-FormlineSimulated", "YES"],
                environment: [:]
            )
        )
    }

    func testOtherArgumentsAreIgnored() {
        XCTAssertFalse(
            RuntimeMode.requestsSimulation(
                arguments: ["Formline", "-NSDoubleLocalizedStrings", "YES", "FormlineSimulated", "YES"],
                environment: [:]
            )
        )
    }

    // MARK: - Environment

    func testEnvironmentVariableSelectsSimulatedMode() {
        XCTAssertEqual(
            RuntimeMode.detect(
                arguments: ["Formline"],
                environment: ["FORMLINE_SIMULATED": "1"],
                hasCamera: true
            ),
            .simulated
        )
        XCTAssertEqual(
            RuntimeMode.detect(
                arguments: ["Formline"],
                environment: ["FORMLINE_SIMULATED": "0"],
                hasCamera: true
            ),
            .device
        )
    }

    func testLaunchArgumentTakesPrecedenceOverEnvironmentVariable() {
        XCTAssertFalse(
            RuntimeMode.requestsSimulation(
                arguments: ["Formline", "-FormlineSimulated", "NO"],
                environment: ["FORMLINE_SIMULATED": "1"]
            )
        )
    }

    func testEmptySimulatorIdentifierIsNotTheSimulator() {
        XCTAssertFalse(RuntimeMode.isSimulator(environment: ["SIMULATOR_UDID": ""]))
        XCTAssertFalse(RuntimeMode.isSimulator(environment: [:]))
        XCTAssertTrue(RuntimeMode.isSimulator(environment: simulatorEnvironment))
    }

    func testConstantsMatchTheDocumentedLaunchInterface() {
        XCTAssertEqual(RuntimeMode.simulatedLaunchArgument, "-FormlineSimulated")
        XCTAssertEqual(RuntimeMode.simulatedEnvironmentKey, "FORMLINE_SIMULATED")
        XCTAssertEqual(Set(RuntimeMode.allCases), [.device, .simulated])
    }
}
