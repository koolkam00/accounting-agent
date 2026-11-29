#!/usr/bin/env python3
"""Tests for ci_ios_tools.py. Runs anywhere:  python3 -B Scripts/lib/test_ci_ios_tools.py"""

import io
import os
import plistlib
import sys
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import ci_ios_tools as tools  # noqa: E402


def make_xcode(root, name, version, build, license_type=None):
    contents = os.path.join(root, name, "Contents")
    os.makedirs(os.path.join(contents, "Resources"))
    os.makedirs(os.path.join(contents, "Developer"))
    with open(os.path.join(contents, "version.plist"), "wb") as handle:
        plistlib.dump({"CFBundleShortVersionString": version, "ProductBuildVersion": build}, handle)
    if license_type:
        with open(os.path.join(contents, "Resources", "LicenseInfo.plist"), "wb") as handle:
            plistlib.dump({"licenseType": license_type}, handle)
    return os.path.join(root, name)


def device(name, udid, type_suffix=None, available=True, state="Shutdown"):
    return {
        "name": name,
        "udid": udid,
        "isAvailable": available,
        "state": state,
        "deviceTypeIdentifier": "com.apple.CoreSimulator.SimDeviceType." + (type_suffix or name.replace(" ", "-")),
    }


# Shaped like the hosted "xcode-27" image: three iOS runtimes, one of them holding only an unusual device.
SIMCTL = {
    "devices": {
        "com.apple.CoreSimulator.SimRuntime.iOS-27-0": [
            device("iPhone 17", "A-270"),
            device("iPhone 18 Pro", "B-270"),
            device("iPad (A16)", "C-270", "iPad-A16"),
        ],
        "com.apple.CoreSimulator.SimRuntime.iOS-27-1": [device("iPhone Duo", "D-271")],
        "com.apple.CoreSimulator.SimRuntime.iOS-27-2": [
            device("iPhone Duo", "D-272"),
            device("iPhone 18 Pro Max", "E-272"),
            device("iPhone 17", "A-272"),
            device("iPhone 17e", "F-272"),
            device("iPhone Air", "G-272"),
        ],
        "com.apple.CoreSimulator.SimRuntime.watchOS-27-2": [device("Apple Watch Series 11 (46mm)", "W-272")],
        "com.apple.CoreSimulator.SimRuntime.tvOS-27-2": [device("Apple TV", "T-272")],
    }
}


class VersionTests(unittest.TestCase):
    def test_parse_version(self):
        self.assertEqual(tools.parse_version("27.2"), (27, 2, 0))
        self.assertEqual(tools.parse_version("26.4.1"), (26, 4, 1))
        self.assertEqual(tools.parse_version("27"), (27, 0, 0))
        self.assertIsNone(tools.parse_version(""))
        self.assertIsNone(tools.parse_version(None))
        self.assertIsNone(tools.parse_version("beta"))


class XcodeSelectionTests(unittest.TestCase):
    def test_picks_newest_stable_and_ignores_symlinks_and_prereleases(self):
        with tempfile.TemporaryDirectory() as root:
            make_xcode(root, "Xcode_27.1.app", "27.1", "27A9275")
            newest = make_xcode(root, "Xcode_27.2.app", "27.2", "27B52")
            make_xcode(root, "Xcode_27.app", "27.0", "27A266a")
            make_xcode(root, "Xcode_28.0_beta_2.app", "28.0", "28A5123b")
            make_xcode(root, "Xcode_27.3_Release_Candidate.app", "27.3", "27C90")
            make_xcode(root, "Xcode_27.4.app", "27.4", "27D5011a", license_type="Beta")
            os.symlink(os.path.join(root, "Xcode_27.1.app"), os.path.join(root, "Xcode.app"))
            os.symlink(os.path.join(root, "Xcode_27.2.app"), os.path.join(root, "Xcode_27.2.0.app"))

            chosen = tools.pick_xcode(root)
            self.assertEqual(chosen["path"], os.path.realpath(newest))
            self.assertEqual(chosen["version_text"], "27.2")
            self.assertEqual(chosen["build"], "27B52")

            listed = tools.list_xcodes(root)
            self.assertEqual(len(listed), 6, "symlinks must not create duplicates")
            self.assertEqual([x["version_text"] for x in listed], ["28.0", "27.4", "27.3", "27.2", "27.1", "27.0"])
            self.assertEqual([x["prerelease"] for x in listed], [True, True, True, False, False, False])

    def test_default_xcode_app_alone_is_used(self):
        with tempfile.TemporaryDirectory() as root:
            only = make_xcode(root, "Xcode.app", "26.6", "17F113", license_type="GM")
            self.assertEqual(tools.pick_xcode(root)["path"], os.path.realpath(only))

    def test_nothing_usable(self):
        with tempfile.TemporaryDirectory() as root:
            self.assertIsNone(tools.pick_xcode(root))
            os.makedirs(os.path.join(root, "Xcode_broken.app", "Contents"))
            make_xcode(root, "Xcode-beta.app", "28.0", "28A1")
            self.assertIsNone(tools.pick_xcode(root))
            self.assertEqual(tools.main(["pick-xcode", "--search-dir", root]), 1)

    def test_other_apps_matching_the_pattern_are_not_xcodes(self):
        # The Xcodes version manager lives at /Applications/Xcodes.app: it matches Xcode*.app and has a
        # version, but no Contents/Developer, so it can never be a developer directory.
        with tempfile.TemporaryDirectory() as root:
            contents = os.path.join(root, "Xcodes.app", "Contents")
            os.makedirs(contents)
            with open(os.path.join(contents, "Info.plist"), "wb") as handle:
                plistlib.dump({"CFBundleShortVersionString": "99.0"}, handle)
            self.assertEqual(tools.list_xcodes(root), [])
            self.assertIsNone(tools.pick_xcode(root))
            real = make_xcode(root, "Xcode_27.2.app", "27.2", "27B52")
            self.assertEqual(tools.pick_xcode(root)["path"], os.path.realpath(real))

    def test_prerelease_names(self):
        for name in ["Xcode_16_beta_6.app", "Xcode-beta.app", "Xcode_16.1_Release_Candidate.app", "Xcode_26_RC.app", "Xcode_26.0-rc2.app"]:
            self.assertTrue(tools.PRERELEASE_NAME.search(name), name)
        for name in ["Xcode.app", "Xcode_27.2.app", "Xcode_26.4.1.app", "Xcode_arch.app"]:
            self.assertFalse(tools.PRERELEASE_NAME.search(name), name)


class SimulatorSelectionTests(unittest.TestCase):
    def test_prefers_plain_iphone_on_newest_supported_runtime(self):
        chosen = tools.pick_simulator(SIMCTL, "27.2")
        self.assertEqual((chosen["name"], chosen["udid"], chosen["runtime_text"]), ("iPhone 17", "A-272", "27.2"))

    def test_does_not_use_runtimes_newer_than_the_sdk(self):
        chosen = tools.pick_simulator(SIMCTL, "27.1")
        self.assertEqual((chosen["name"], chosen["udid"]), ("iPhone 17", "A-270"))
        chosen = tools.pick_simulator(SIMCTL, "27.0")
        self.assertEqual(chosen["udid"], "A-270")

    def test_unknown_sdk_uses_newest_runtime(self):
        self.assertEqual(tools.pick_simulator(SIMCTL, None)["udid"], "A-272")
        self.assertEqual(tools.pick_simulator(SIMCTL, "")["udid"], "A-272")

    def test_falls_back_when_every_runtime_is_newer_than_the_sdk(self):
        self.assertEqual(tools.pick_simulator(SIMCTL, "26.5")["udid"], "A-272")

    def test_only_iphones_and_only_available_devices(self):
        simctl = {
            "devices": {
                "com.apple.CoreSimulator.SimRuntime.iOS-26-5": [
                    device("iPad Pro 13-inch (M5)", "PAD"),
                    device("iPhone 17", "GONE", available=False),
                    device("iPhone 17 Pro", "PRO"),
                    device("iPhone Air", "AIR"),
                ]
            }
        }
        self.assertEqual(tools.pick_simulator(simctl, "26.5")["udid"], "PRO")
        self.assertEqual(
            [c["udid"] for c in tools.simulator_candidates(simctl, "26.5")], ["PRO", "AIR"]
        )

    def test_no_iphone_at_all(self):
        self.assertIsNone(tools.pick_simulator({"devices": {}}, "27.2"))
        self.assertIsNone(tools.pick_simulator({}, None))
        self.assertIsNone(
            tools.pick_simulator({"devices": {"com.apple.CoreSimulator.SimRuntime.watchOS-27-2": [device("Apple Watch", "W")]}})
        )

    def test_runtimes_older_than_the_deployment_target_are_never_used(self):
        # A plain "iPhone 15" on iOS 17.5 must not beat a usable device: the app's deployment target is
        # iOS 18.0, so nothing built for it installs there.
        simctl = {
            "devices": {
                "com.apple.CoreSimulator.SimRuntime.iOS-17-5": [device("iPhone 15", "TOO-OLD")],
                "com.apple.CoreSimulator.SimRuntime.iOS-18-0": [device("iPhone 16 Pro", "EDGE")],
                "com.apple.CoreSimulator.SimRuntime.iOS-27-2": [device("iPhone 18 Pro", "NEW"), device("iPhone Duo", "DUO")],
            }
        }
        self.assertEqual(tools.pick_simulator(simctl, "27.2")["udid"], "TOO-OLD", "without a minimum the old runtime wins")
        self.assertEqual(tools.pick_simulator(simctl, "27.2", "18.0")["udid"], "NEW")
        self.assertEqual(
            [c["udid"] for c in tools.simulator_candidates(simctl, "27.2", "18.0")], ["NEW", "EDGE", "DUO"]
        )
        # The minimum is a hard limit, unlike the SDK ceiling: no fallback to an older runtime.
        only_old = {"devices": {"com.apple.CoreSimulator.SimRuntime.iOS-17-5": [device("iPhone 15", "TOO-OLD")]}}
        self.assertIsNone(tools.pick_simulator(only_old, "27.2", "18.0"))
        # An empty or unreadable minimum means "no limit".
        self.assertEqual(tools.pick_simulator(only_old, "27.2", "")["udid"], "TOO-OLD")
        self.assertEqual(tools.pick_simulator(SIMCTL, "27.2", "18.0")["udid"], "A-272")

    def test_command_reports_the_minimum_when_nothing_qualifies(self):
        with tempfile.TemporaryDirectory() as root:
            listing = os.path.join(root, "devices.json")
            with open(listing, "w", encoding="utf-8") as handle:
                handle.write('{"devices": {"com.apple.CoreSimulator.SimRuntime.iOS-17-5": [{"name": "iPhone 15", "udid": "U", "isAvailable": true}]}}')
            argv = ["pick-simulator", "--devices-json", listing, "--sdk-version", "27.2", "--min-version", "18.0"]
            buffer, errors = io.StringIO(), io.StringIO()
            with redirect_stdout(buffer), redirect_stderr(errors):
                self.assertEqual(tools.main(argv), 1)
            self.assertEqual(buffer.getvalue(), "")
            self.assertIn("on iOS 18.0 or later", errors.getvalue())
            buffer = io.StringIO()
            with redirect_stdout(buffer):
                self.assertEqual(tools.main(argv[:-2]), 0)
            self.assertEqual(buffer.getvalue().split("\t")[0], "U")

    def test_old_style_runtime_keys(self):
        simctl = {"devices": {"iOS 18.2": [device("iPhone 16", "OLD")]}}
        chosen = tools.pick_simulator(simctl, "18.2")
        self.assertEqual((chosen["udid"], chosen["runtime_text"]), ("OLD", "18.2"))


class SchemeSelectionTests(unittest.TestCase):
    def test_single_product_package(self):
        listing = {"workspace": {"name": "Core", "schemes": ["Core"]}}
        self.assertEqual(tools.pick_scheme(listing, "Core", "Core"), "Core")

    def test_package_whose_name_differs_from_its_folder(self):
        listing = {"workspace": {"name": "Resources", "schemes": ["FormlineResources"]}}
        self.assertEqual(tools.pick_scheme(listing, "FormlineResources", "Resources"), "FormlineResources")

    def test_multi_product_package_uses_the_umbrella_scheme(self):
        listing = {"workspace": {"name": "TestSupport", "schemes": ["TestSupport", "TestSupport-Package", "Fixtures"]}}
        self.assertEqual(tools.pick_scheme(listing, "TestSupport", "TestSupport"), "TestSupport-Package")

    def test_own_scheme_wins_over_schemes_of_dependencies(self):
        # The list may include schemes of the package's local dependencies. MetricsKit has one product,
        # so its scheme is "MetricsKit"; the umbrella scheme belongs to a dependency and would run the
        # dependency's tests under MetricsKit's name.
        listing = {"workspace": {"name": "MetricsKit", "schemes": ["Core", "FormlineResources", "TestSupport-Package", "MetricsKit", "TestSupport"]}}
        self.assertEqual(tools.pick_scheme(listing, "MetricsKit", "MetricsKit", ["MetricsKit"]), "MetricsKit")
        # Its own umbrella still wins when it exists.
        listing["workspace"]["schemes"].append("MetricsKit-Package")
        self.assertEqual(tools.pick_scheme(listing, "MetricsKit", "MetricsKit", ["MetricsKit", "MetricsFixtures"]), "MetricsKit-Package")

    def test_single_product_named_differently_from_the_package(self):
        listing = {"workspace": {"name": "Tools", "schemes": ["Core", "Other-Package", "ClipKit"]}}
        self.assertEqual(tools.pick_scheme(listing, "clip-tools", "Tools", ["ClipKit"]), "ClipKit")
        self.assertEqual(
            tools.manifest_product_names(
                'products: [.library(name: "ClipKit", targets: ["ClipKit"]), .executable(\n name: "clip", targets: ["clip"])]'
            ),
            ["ClipKit", "clip"],
        )
        self.assertEqual(tools.manifest_product_names("let x = 1"), [])

    def test_fallbacks(self):
        # Nothing carries this package's name. A lone umbrella scheme is the best guess; with several,
        # the choice is simply the first scheme that is not a test scheme.
        listing = {"workspace": {"schemes": ["A-Package", "B-Package", "Plain"]}}
        self.assertEqual(tools.pick_scheme(listing, "X", "Y"), "A-Package")
        self.assertEqual(tools.pick_scheme({"workspace": {"schemes": ["ATests", "Lone-Package"]}}, "X", "Y"), "Lone-Package")
        self.assertEqual(tools.pick_scheme({"workspace": {"schemes": ["Other", "OtherTests"]}}, "X", "Y"), "Other")
        self.assertEqual(tools.pick_scheme({"project": {"schemes": ["OnlyTests"]}}, "X", "Y"), "OnlyTests")
        self.assertIsNone(tools.pick_scheme({"workspace": {"schemes": []}}, "X", "Y"))
        self.assertIsNone(tools.pick_scheme({}, "X", "Y"))

    def test_json_with_surrounding_noise(self):
        text = 'Command line invocation:\n    xcodebuild -list -json\n\n{\n  "workspace" : {\n    "name" : "Core",\n    "schemes" : [\n      "Core"\n    ]\n  }\n}\n'
        self.assertEqual(tools.pick_scheme(tools.extract_json(text), "Core", "Core"), "Core")
        with self.assertRaises(ValueError):
            tools.extract_json("xcodebuild: error: something went wrong")

    def test_command_guesses_the_conventional_name_when_the_listing_is_unreadable(self):
        with tempfile.TemporaryDirectory() as root:
            listing = os.path.join(root, "list.json")
            manifest = os.path.join(root, "Package.swift")
            with open(listing, "w", encoding="utf-8") as handle:
                handle.write("xcodebuild: error: unexpected output\n")
            with open(manifest, "w", encoding="utf-8") as handle:
                handle.write('let package = Package(\n    name: "FormlineResources"\n)\n')
            argv = ["pick-scheme", "--list-json", listing, "--manifest", manifest, "--directory-name", "Resources"]
            buffer, errors = io.StringIO(), io.StringIO()
            with redirect_stdout(buffer), redirect_stderr(errors):
                self.assertEqual(tools.main(argv), 0)
            self.assertEqual(buffer.getvalue().strip(), "FormlineResources")
            self.assertIn("guessing 'FormlineResources'", errors.getvalue())

            with open(listing, "w", encoding="utf-8") as handle:
                handle.write('{"workspace": {"name": "Resources", "schemes": ["FormlineResources"]}}')
            buffer = io.StringIO()
            with redirect_stdout(buffer):
                self.assertEqual(tools.main(argv), 0)
            self.assertEqual(buffer.getvalue().strip(), "FormlineResources")

    def test_manifest_package_name(self):
        manifest = '// swift-tools-version: 6.0\nimport PackageDescription\n\nlet package = Package(\n    name: "FormlineResources",\n    products: [.library(name: "Other", targets: ["Other"])]\n)\n'
        self.assertEqual(tools.manifest_package_name(manifest), "FormlineResources")
        self.assertIsNone(tools.manifest_package_name("let x = 1"))


BUILD_LOG = """# step: app-build-for-testing
# cmd: xcodebuild build-for-testing
CompileSwift normal arm64 /w/repo/Formline/App/FormlineApp.swift (in target 'Formline' from project 'Formline')
/w/repo/Formline/App/FormlineApp.swift:12:9: error: cannot find 'RuntimeModee' in scope
        runtimeMode = RuntimeModee.current()
                      ^~~~~~~~~~~~
/w/repo/Formline/App/FormlineApp.swift:12:9: error: cannot find 'RuntimeModee' in scope
/w/repo/Formline/Packages/Store/Sources/Store/A.swift:3:1: warning: unused variable
ld: symbol(s) not found for architecture arm64
The following build commands failed:
\tSwiftCompile normal arm64 /w/repo/Formline/App/FormlineApp.swift (in target 'Formline' from project 'Formline')
(1 failure)
** TEST BUILD FAILED **
"""

TEST_LOG = """# step: pkg-Store
Test Suite 'All tests' started at 2026-11-29 10:00:00.000.
Test Case '-[StoreTests.ExportTests testRoundTrip]' started.
/w/repo/Formline/Packages/Store/Tests/StoreTests/ExportTests.swift:41: error: -[StoreTests.ExportTests testRoundTrip] : XCTAssertEqual failed: ("1") is not equal to ("2")
Test Case '-[StoreTests.ExportTests testRoundTrip]' failed (0.012 seconds).
Test Case '-[StoreTests.ExportTests testOther]' passed (0.001 seconds).
Test Suite 'All tests' failed at 2026-11-29 10:00:01.000.
\t Executed 2 tests, with 1 failure (0 unexpected) in 0.013 (0.014) seconds
Failing tests:
\tExportTests.testRoundTrip()

** TEST FAILED **
"""

PASS_LOG = """# step: pkg-Core
error: this line is in a passing step and must never be reported
Test Suite 'All tests' passed at 2026-11-29 10:00:01.000.
\t Executed 35 tests, with 0 failures (0 unexpected) in 0.2 (0.2) seconds
** TEST SUCCEEDED **
"""


class SummaryTests(unittest.TestCase):
    def write(self, directory, name, text):
        path = os.path.join(directory, name)
        with open(path, "w", encoding="utf-8") as handle:
            handle.write(text)
        return path

    def run_summary(self, status_rows, logs, plan=None, extra=None):
        with tempfile.TemporaryDirectory() as root:
            logs_dir = os.path.join(root, "logs")
            os.makedirs(logs_dir)
            for name, text in logs.items():
                self.write(logs_dir, name, text)
            status = self.write(root, "status.tsv", "".join("\t".join(row) + "\n" for row in status_rows))
            argv = ["summary", "--status", status, "--logs", logs_dir, "--root", "/w/repo/Formline"]
            if plan is not None:
                argv += ["--plan", self.write(root, "plan.txt", "\n".join(plan) + "\n")]
            env = self.write(
                root,
                "toolchain.env",
                "FORMLINE_XCODE_VERSION='27.2 (27B52)'\nFORMLINE_SIMULATOR='iPhone 17 (iOS 27.2)'\nDEVELOPER_DIR=/x\n",
            )
            argv += ["--env", env] + (extra or [])
            buffer = io.StringIO()
            with redirect_stdout(buffer):
                code = tools.main(argv)
            return code, buffer.getvalue().splitlines()

    def test_all_pass(self):
        code, lines = self.run_summary(
            [["setup-inventory", "PASS", "1", "", ""], ["pkg-Core", "PASS", "80", "pkg-Core.log", "scheme Core"]],
            {"pkg-Core.log": PASS_LOG},
            plan=["setup-inventory", "pkg-Core"],
        )
        self.assertEqual(code, 0)
        self.assertEqual(lines[-1], "=== RESULT: PASS - 2 of 2 steps passed ===")
        self.assertIn("Xcode 27.2 (27B52) | simulator iPhone 17 (iOS 27.2)", lines[1])
        core = [line for line in lines if line.startswith("pkg-Core")][0]
        self.assertIn("scheme Core; 35 tests, 0 failures", core)
        self.assertFalse(any("must never be reported" in line for line in lines))
        self.assertFalse(any(line.startswith("---") for line in lines))

    def test_failures_are_reported_once_with_their_first_step(self):
        code, lines = self.run_summary(
            [
                ["pkg-Core", "PASS", "80", "pkg-Core.log", "scheme Core"],
                ["pkg-Store", "FAIL", "70", "pkg-Store.log", "scheme Store; exit 65"],
                ["app-build-for-testing", "FAIL", "200", "app-build-for-testing.log", "exit 65"],
                ["app-test", "SKIP", "0", "", "build-for-testing failed"],
            ],
            {"pkg-Core.log": PASS_LOG, "pkg-Store.log": TEST_LOG, "app-build-for-testing.log": BUILD_LOG},
            plan=["pkg-Core", "pkg-Store", "app-build-for-testing", "app-test", "watch-build"],
        )
        self.assertEqual(code, 1)
        self.assertEqual(
            lines[-1],
            "=== RESULT: FAIL - 4 of 5 steps not PASS: pkg-Store app-build-for-testing app-test watch-build ===",
        )
        text = "\n".join(lines)
        self.assertEqual(text.count("cannot find 'RuntimeModee' in scope"), 1, "duplicate lines are reported once")
        self.assertIn("[app-build-for-testing] App/FormlineApp.swift:12:9: error: cannot find 'RuntimeModee' in scope", lines)
        self.assertIn("[app-build-for-testing] ld: symbol(s) not found for architecture arm64", lines)
        self.assertIn("[app-build-for-testing] ** TEST BUILD FAILED **", lines)
        self.assertTrue(any(line.startswith("[app-build-for-testing] SwiftCompile normal arm64") for line in lines))
        self.assertFalse(any("warning: unused variable" in line for line in lines))
        self.assertIn(
            '[pkg-Store] Packages/Store/Tests/StoreTests/ExportTests.swift:41: error: -[StoreTests.ExportTests testRoundTrip] : XCTAssertEqual failed: ("1") is not equal to ("2")',
            lines,
        )
        self.assertIn("[pkg-Store] Test Case '-[StoreTests.ExportTests testRoundTrip]' failed (0.012 seconds).", lines)
        self.assertIn("[pkg-Store] ExportTests.testRoundTrip()", lines)
        tests_header = lines.index("--- failed tests (unique lines) ---")
        errors_header = lines.index("--- build / tool errors (unique lines, first step that showed them) ---")
        self.assertLess(errors_header, tests_header)
        self.assertLess(lines.index("[pkg-Store] ** TEST FAILED **"), tests_header)
        store = [line for line in lines if line.startswith("pkg-Store")][0]
        self.assertIn("2 tests, 1 failures", store)
        watch = [line for line in lines if line.startswith("watch-build")][0]
        self.assertIn("NOT-RUN", watch)

    def test_failed_step_without_recognisable_lines_shows_its_log_tail(self):
        log = "# step: xcodegen-generate\nLoading project\nsomething odd happened\nexit status 3\n"
        code, lines = self.run_summary(
            [["xcodegen-generate", "FAIL", "2", "xcodegen-generate.log", "exit 3"]], {"xcodegen-generate.log": log}
        )
        self.assertEqual(code, 1)
        self.assertIn("[xcodegen-generate log tail] something odd happened", lines)
        self.assertIn("[xcodegen-generate log tail] exit status 3", lines)

    def test_interrupted_step_is_reported_with_its_log(self):
        # The job was stopped while pkg-Store was running: its log exists but has no '# finished:' line
        # and no status row. pkg-Sync never started. pkg-Core left a finished log from an earlier run.
        running = "# step: pkg-Store\n# started: 2026-11-29T10:00:00Z\nCompiling Store SessionRow.swift\nTesting started\n"
        finished = PASS_LOG + "# finished: PASS, exit 0, 80s\n"
        code, lines = self.run_summary(
            [["setup-inventory", "PASS", "1", "", ""]],
            {"pkg-Store.log": running, "pkg-Core.log": finished},
            plan=["setup-inventory", "pkg-Core", "pkg-Store", "pkg-Sync"],
        )
        self.assertEqual(code, 1)
        store = [line for line in lines if line.startswith("pkg-Store")][0]
        self.assertIn("NO-RESULT", store)
        self.assertIn("interrupted", store)
        self.assertIn("[pkg-Store log tail] Testing started", lines)
        self.assertIn("NOT-RUN", [line for line in lines if line.startswith("pkg-Sync")][0])
        self.assertIn("NOT-RUN", [line for line in lines if line.startswith("pkg-Core")][0])
        self.assertEqual(lines[-1], "=== RESULT: FAIL - 3 of 4 steps not PASS: pkg-Core pkg-Store pkg-Sync ===")

    def test_later_status_row_replaces_earlier_one(self):
        code, lines = self.run_summary(
            [["pkg-Core", "FAIL", "5", "", "first try"], ["pkg-Core", "PASS", "6", "", "second try"]], {}
        )
        self.assertEqual(code, 0)
        self.assertEqual(len([line for line in lines if line.startswith("pkg-Core")]), 1)

    def test_empty_status_fails(self):
        code, lines = self.run_summary([], {})
        self.assertEqual(code, 1)
        self.assertEqual(lines[-1], "=== RESULT: FAIL - no step recorded a status ===")

    def test_zero_tests_is_called_out(self):
        log = "Test Suite 'All tests' passed at x.\n\t Executed 0 tests, with 0 failures (0 unexpected) in 0.0 (0.0) seconds\n"
        code, lines = self.run_summary([["pkg-Empty", "PASS", "5", "pkg-Empty.log", ""]], {"pkg-Empty.log": log})
        self.assertIn("NO TESTS RAN", [line for line in lines if line.startswith("pkg-Empty")][0])

    def test_digest_is_capped(self):
        errors = "".join("/w/repo/Formline/A.swift:%d:1: error: problem number %d\n" % (i, i) for i in range(900))
        failures = "".join("Test Case '-[S.T test%d]' failed (0.001 seconds).\n" % i for i in range(300))
        code, lines = self.run_summary(
            [["app-test", "FAIL", "9", "app-test.log", ""]], {"app-test.log": errors + failures}, extra=["--max-lines", "400"]
        )
        digest = [line for line in lines if line.startswith("[app-test]") or line.startswith("... ")]
        self.assertEqual(len(digest), 400)
        self.assertEqual(len([line for line in digest if "Test Case" in line]), 132)
        self.assertIn("... 634 more error lines not shown (see the uploaded logs)", lines)
        self.assertIn("... 168 more failed-test lines not shown (see the uploaded logs)", lines)
        self.assertTrue(lines[-1].startswith("=== RESULT: FAIL"))

    def test_count_tests_sums_every_bundle(self):
        log = (
            "Test Suite 'All tests' passed at x.\n\t Executed 14 tests, with 0 failures (0 unexpected) in 0.1 (0.1) seconds\n"
            "Test Suite 'Selected tests' passed at x.\n\t Executed 99 tests, with 0 failures (0 unexpected) in 0.1 (0.1) seconds\n"
            "Test Suite 'All tests' failed at x.\n\t Executed 1 test, with 1 failure (0 unexpected) in 9.1 (9.1) seconds\n"
        )
        self.assertEqual(tools.count_tests(log.splitlines()), (15, 1))
        self.assertIsNone(tools.count_tests(["** BUILD SUCCEEDED **"]))


if __name__ == "__main__":
    unittest.main()
