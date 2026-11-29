import XCTest
@testable import Formline

/// Checks the Info.plist that XcodeGen writes from `project.yml`, and the privacy manifest, as they
/// are actually bundled into the app. These tests are hosted by the app, so `Bundle.main` is Formline.app.
final class BundleConfigurationTests: XCTestCase {
    private var info: [String: Any] { Bundle.main.infoDictionary ?? [:] }

    func testTestsAreHostedByTheApp() {
        XCTAssertEqual(Bundle.main.bundleIdentifier, "app.formline.ios")
    }

    // MARK: - Purpose strings (contract C2)

    func testCameraPurposeString() {
        XCTAssertEqual(
            info["NSCameraUsageDescription"] as? String,
            "Formline films your run to measure your running form. Video is analysed on this iPhone and stays here unless you share it."
        )
    }

    func testMotionPurposeString() {
        XCTAssertEqual(
            info["NSMotionUsageDescription"] as? String,
            "Formline uses motion sensors to check the phone is level and steady while filming."
        )
    }

    func testHealthReadPurposeString() {
        XCTAssertEqual(
            info["NSHealthShareUsageDescription"] as? String,
            "Formline reads your running workouts to show how your form changes during a run. It never writes to Health, and this data stays on this device."
        )
    }

    /// Hard constraints (spec §1): the app asks for the camera, motion and Health READ access and for
    /// nothing else. Every permission purpose string is an `NS…UsageDescription` key, so requiring the
    /// set of such keys to be exactly these three also proves that no sound-capture, Health-write,
    /// ad-tracking or voice-recognition permission string has been added.
    func testOnlyTheThreeContractPurposeStringsExist() {
        let purposeKeys = info.keys.filter { $0.hasPrefix("NS") && $0.hasSuffix("UsageDescription") }
        XCTAssertEqual(
            Set(purposeKeys),
            ["NSCameraUsageDescription", "NSMotionUsageDescription", "NSHealthShareUsageDescription"]
        )
    }

    // MARK: - Other Info.plist keys

    func testExportComplianceDeclaration() {
        XCTAssertEqual(info["ITSAppUsesNonExemptEncryption"] as? Bool, false)
    }

    func testLaunchScreenIsDeclared() {
        XCTAssertNotNil(info["UILaunchScreen"] as? [String: Any])
    }

    func testVersionComesFromTheBuildSettings() {
        XCTAssertEqual(info["CFBundleShortVersionString"] as? String, "0.1.0")
        XCTAssertNotNil(info["CFBundleVersion"] as? String)
    }

    func testContinuedProcessingIdentifierIsPermitted() {
        let permitted = info["BGTaskSchedulerPermittedIdentifiers"] as? [String] ?? []
        XCTAssertEqual(permitted, [BackgroundTaskIdentifiers.analysisWildcard])
        XCTAssertTrue(BackgroundTaskIdentifiers.analysisWildcard.hasPrefix("app.formline.ios."))
        XCTAssertTrue(BackgroundTaskIdentifiers.analysisWildcard.hasSuffix(".*"))
        XCTAssertEqual(
            BackgroundTaskIdentifiers.analysisIdentifier(for: "ABC"),
            "app.formline.ios.analysis.ABC"
        )
    }

    func testOnlyTheProcessingBackgroundModeIsDeclared() {
        // Background processing only: no playback, location, fetch, VoIP or remote-notification mode.
        XCTAssertEqual(info["UIBackgroundModes"] as? [String], ["processing"])
    }

    // MARK: - Privacy manifest

    func testPrivacyManifestDeclaresNoTrackingAndNoCollectedData() throws {
        let url = try XCTUnwrap(
            Bundle.main.url(forResource: "PrivacyInfo", withExtension: "xcprivacy"),
            "PrivacyInfo.xcprivacy must be bundled with the app"
        )
        let data = try Data(contentsOf: url)
        let manifest = try XCTUnwrap(
            PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any]
        )

        XCTAssertEqual(manifest["NSPrivacyTracking"] as? Bool, false)
        XCTAssertEqual((manifest["NSPrivacyTrackingDomains"] as? [Any])?.count, 0)
        XCTAssertEqual((manifest["NSPrivacyCollectedDataTypes"] as? [Any])?.count, 0)

        let accessed = try XCTUnwrap(manifest["NSPrivacyAccessedAPITypes"] as? [[String: Any]])
        let reasonsByCategory = Dictionary(
            uniqueKeysWithValues: accessed.compactMap { entry -> (String, [String])? in
                guard let category = entry["NSPrivacyAccessedAPIType"] as? String,
                      let reasons = entry["NSPrivacyAccessedAPITypeReasons"] as? [String]
                else { return nil }
                return (category, reasons)
            }
        )
        XCTAssertEqual(
            reasonsByCategory,
            [
                "NSPrivacyAccessedAPICategoryUserDefaults": ["CA92.1"],
                "NSPrivacyAccessedAPICategoryFileTimestamp": ["C617.1"],
            ]
        )
    }

    // MARK: - Shell copy

    func testProductPromiseIsTheSpecWording() {
        XCTAssertEqual(ProductCopy.promise, "See how you run, know what's real, and watch it change.")
    }

    /// Contract A.11: user-facing strings never contain the banned patterns. `CopySafety` (Core) is
    /// reached through the app, which links it; this test target links no package of its own.
    func testShellCopyPassesCopySafety() {
        XCTAssertEqual(ProductCopy.all.count, 3)
        for text in ProductCopy.all {
            XCTAssertFalse(text.isEmpty)
            XCTAssertEqual(ProductCopy.violations(in: text), [], "banned copy pattern in: \(text)")
        }
    }

    func testPurposeStringsPassCopySafety() {
        for key in ["NSCameraUsageDescription", "NSMotionUsageDescription", "NSHealthShareUsageDescription"] {
            let text = info[key] as? String ?? ""
            XCTAssertFalse(text.isEmpty, "\(key) is missing")
            XCTAssertEqual(ProductCopy.violations(in: text), [], "banned copy pattern in \(key)")
        }
    }

    func testCopySafetyIsActuallyApplied() {
        // Guards against the lint above passing only because the check stopped working. The banned word
        // is assembled at run time so that this file never contains one for a static scan to find.
        let probe = ["A med", "ical claim"].joined()
        XCTAssertFalse(ProductCopy.violations(in: probe).isEmpty)
    }
}
