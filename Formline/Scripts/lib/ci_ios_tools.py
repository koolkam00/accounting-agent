#!/usr/bin/env python3
"""Pure helpers for Scripts/ci-ios.sh: choosing an Xcode, a simulator and a package scheme, and
writing the end-of-job summary. No Xcode is needed to run or test this file (see test_ci_ios_tools.py).

Standard library only; written for Python 3.9+ (the oldest Python that ships with Xcode).
"""

import argparse
import glob
import json
import os
import plistlib
import re
import sys

# ----------------------------------------------------------------------------------------------------
# Versions
# ----------------------------------------------------------------------------------------------------


def parse_version(text):
    """'27.2' -> (27, 2, 0). Unknown or empty text -> None."""
    if not text:
        return None
    numbers = re.findall(r"\d+", str(text))
    if not numbers:
        return None
    parts = [int(n) for n in numbers[:3]]
    while len(parts) < 3:
        parts.append(0)
    return tuple(parts)


# ----------------------------------------------------------------------------------------------------
# Xcode selection: the newest installed Xcode that is not a beta or a release candidate
# ----------------------------------------------------------------------------------------------------

PRERELEASE_NAME = re.compile(r"(beta|release[ _-]?candidate|(^|[ _.-])rc([ _.-]|\d|$))", re.IGNORECASE)


def _read_plist(path):
    try:
        with open(path, "rb") as handle:
            return plistlib.load(handle)
    except Exception:  # missing, unreadable or malformed: the caller falls back
        return {}


def describe_xcode(app_path):
    """Version facts for one Xcode.app, or None when the bundle is not a usable Xcode.

    A bundle without Contents/Developer cannot be a DEVELOPER_DIR: other apps match the Xcode*.app
    pattern too (the Xcodes version manager, for one) and must never be chosen.
    """
    real = os.path.realpath(app_path)
    if not os.path.isdir(os.path.join(real, "Contents", "Developer")):
        return None
    info = _read_plist(os.path.join(real, "Contents", "version.plist"))
    if not info.get("CFBundleShortVersionString"):
        info = _read_plist(os.path.join(real, "Contents", "Info.plist"))
    version = parse_version(info.get("CFBundleShortVersionString"))
    if version is None:
        return None
    license_type = str(
        _read_plist(os.path.join(real, "Contents", "Resources", "LicenseInfo.plist")).get("licenseType", "")
    )
    prerelease = bool(PRERELEASE_NAME.search(os.path.basename(real))) or license_type.lower() == "beta"
    return {
        "path": real,
        "version": version,
        "version_text": str(info.get("CFBundleShortVersionString")),
        "build": str(info.get("ProductBuildVersion", "")),
        "prerelease": prerelease,
    }


def list_xcodes(search_dir):
    """Every distinct Xcode under search_dir (symlinks resolved), newest first."""
    seen = {}
    for candidate in sorted(glob.glob(os.path.join(search_dir, "Xcode*.app"))):
        facts = describe_xcode(candidate)
        if facts is not None:
            seen.setdefault(facts["path"], facts)
    return sorted(seen.values(), key=lambda x: (x["version"], x["build"], x["path"]), reverse=True)


def pick_xcode(search_dir):
    """The newest stable Xcode, or None when there is none."""
    stable = [x for x in list_xcodes(search_dir) if not x["prerelease"]]
    return stable[0] if stable else None


# ----------------------------------------------------------------------------------------------------
# Simulator selection from `xcrun simctl list devices available -j`
# ----------------------------------------------------------------------------------------------------

IOS_RUNTIME = re.compile(r"iOS[- ](\d+)(?:[-.](\d+))?(?:[-.](\d+))?")
PLAIN_IPHONE = re.compile(r"^iPhone \d+$")  # a mainstream numbered model, whatever the number is
NUMBERED_IPHONE = re.compile(r"^iPhone \d+")


def simulator_candidates(simctl, sdk_version=None, min_version=None):
    """Available iPhone simulators, best first.

    Runtimes older than min_version (the app's iOS deployment target) are never used: nothing built
    for that target can be installed on them. Among the rest, in order (no device name or OS version
    is hard-coded):
    1. runtimes the selected Xcode can drive (runtime major.minor <= its simulator SDK), when any exist;
    2. a plain numbered iPhone, then any numbered iPhone, then any other iPhone;
    3. the newest runtime; 4. name, for a stable result.
    """
    sdk = parse_version(sdk_version)
    minimum = parse_version(min_version)
    candidates = []
    for runtime, devices in (simctl.get("devices") or {}).items():
        match = IOS_RUNTIME.search(runtime)
        if not match:
            continue
        runtime_version = tuple(int(g) if g else 0 for g in match.groups())
        if minimum is not None and runtime_version[:2] < minimum[:2]:
            continue
        for device in devices or []:
            if device.get("isAvailable") is False or device.get("availabilityError"):
                continue
            name = str(device.get("name", ""))
            device_type = str(device.get("deviceTypeIdentifier", ""))
            udid = device.get("udid")
            if not udid or not ("iPhone" in device_type or name.startswith("iPhone")):
                continue
            if PLAIN_IPHONE.match(name):
                shape = 0
            elif NUMBERED_IPHONE.match(name):
                shape = 1
            else:
                shape = 2
            candidates.append(
                {
                    "udid": udid,
                    "name": name,
                    "runtime": runtime_version,
                    "runtime_text": ".".join(str(n) for n in runtime_version[:2]),
                    "state": str(device.get("state", "")),
                    "shape": shape,
                    "supported": sdk is None or runtime_version[:2] <= sdk[:2],
                }
            )
    if any(c["supported"] for c in candidates):
        candidates = [c for c in candidates if c["supported"]]
    candidates.sort(key=lambda c: c["name"])
    candidates.sort(key=lambda c: c["runtime"], reverse=True)
    candidates.sort(key=lambda c: c["shape"])
    return candidates


def pick_simulator(simctl, sdk_version=None, min_version=None):
    candidates = simulator_candidates(simctl, sdk_version, min_version)
    return candidates[0] if candidates else None


# ----------------------------------------------------------------------------------------------------
# Scheme selection from `xcodebuild -list -json` run inside a package directory
# ----------------------------------------------------------------------------------------------------


def extract_json(text):
    """xcodebuild may print notices around the JSON document; take the outermost braces."""
    start = text.find("{")
    end = text.rfind("}")
    if start < 0 or end <= start:
        raise ValueError("no JSON object in xcodebuild -list output")
    return json.loads(text[start : end + 1])


def manifest_package_name(manifest_text):
    """The `name:` of the top-level Package(...) in a Package.swift, or None."""
    match = re.search(r"Package\s*\(\s*name\s*:\s*\"([^\"]+)\"", manifest_text)
    return match.group(1) if match else None


def manifest_product_names(manifest_text):
    """Names of the library and executable products declared in a Package.swift, in order."""
    return re.findall(r"\.(?:library|executable)\s*\(\s*name\s*:\s*\"([^\"]+)\"", manifest_text or "")


def pick_scheme(listing, package_name=None, directory_name=None, product_names=None):
    """The scheme whose test action runs THIS package's tests.

    A package with several products gets an umbrella `<Name>-Package` scheme; a package with one product
    gets a scheme named after that product. The list can also hold schemes that belong to the package's
    dependencies, so the package's own names are always tried before anything else: picking a
    dependency's scheme would run the wrong test suite and report it under this package.
    """
    container = listing.get("workspace") or listing.get("project") or {}
    schemes = [s for s in container.get("schemes") or [] if isinstance(s, str)]
    if not schemes:
        return None
    names = [n for n in (package_name, directory_name) if n]
    for name in names:
        if name + "-Package" in schemes:
            return name + "-Package"
    for name in names:
        if name in schemes:
            return name
    products = [p for p in (product_names or []) if p in schemes]
    if len(products) == 1:
        return products[0]
    # Nothing carries this package's name. Last resort: a lone umbrella scheme, else the first scheme
    # that is not a test scheme; xcodebuild then reports in the step log what it actually ran.
    umbrella = [s for s in schemes if s.endswith("-Package")]
    if len(umbrella) == 1:
        return umbrella[0]
    not_tests = [s for s in schemes if not s.endswith("Tests")]
    return (not_tests or schemes)[0]


# ----------------------------------------------------------------------------------------------------
# Summary
# ----------------------------------------------------------------------------------------------------

ANSI = re.compile(r"\x1b\[[0-9;]*[A-Za-z]")

TEST_FAILURE = re.compile(
    r"(: error: -\[)"  # File.m:12: error: -[Suite test] : XCTAssert...
    r"|(: error: [A-Za-z_][\w.]*\.test\w*)"  # File.swift:12: error: Suite.testName : XCTAssert...
    r"|(Test [Cc]ase .* failed)"
    r"|(^\s*✘ )"  # Swift Testing
    r"|( recorded an issue)"
    r"|(Restarting after unexpected exit, crash, or test timeout)"
    r"|(Test crashed with signal)"
    r"|(Test runner (never began executing|exited))"
)

BUILD_ERROR = re.compile(
    r"(\berror: )"
    r"|(^\s*(Error|ERROR): )"
    r"|(^\s*ld: )"
    r"|(Undefined symbols? for architecture)"
    r"|(\bFatal error: )"
    r"|(^\*\* [A-Z ]*FAILED \*\*)"
    r"|(^Testing failed:)"
    r"|(Spec validation error)"
    r"|(No such module )"
    r"|(Unable to find a (destination|device) matching)"
    r"|(Timed out waiting)"
)

BLOCK_HEADERS = {
    "Failing tests:": "test",
    "The following build commands failed:": "build",
}

EXECUTED = re.compile(r"Executed (\d+) tests?, with (\d+) failures?")
ALL_TESTS = re.compile(r"Test Suite 'All tests' (passed|failed)")
MAX_LINE = 400
NOT_OK_TAIL_LINES = 12


STEP_FINISHED = re.compile(r"^# finished: ")


def interrupted_log(logs_dir, label):
    """The log file name of a step that started but never recorded how it ended, or None.

    Every step writes logs/<label>.log; a step run by ci-ios.sh ends its log with a '# finished:' line.
    A log without that line and without a status row means the step was killed mid-way (job time-out,
    cancelled run), so its log is the only evidence of what it was doing.
    """
    if not logs_dir:
        return None
    name = label + ".log"
    try:
        with open(os.path.join(logs_dir, name), encoding="utf-8", errors="replace") as handle:
            if any(STEP_FINISHED.match(line) for line in handle):
                return None
    except OSError:
        return None
    return name


def load_status(status_path, plan_path=None, logs_dir=None):
    """Rows in first-seen order; a later row for the same step replaces the earlier one.

    Steps listed in the plan without a status row are added as NOT-RUN, or as NO-RESULT when their log
    shows they had started.
    """
    order = []
    rows = {}
    if status_path and os.path.isfile(status_path):
        with open(status_path, encoding="utf-8", errors="replace") as handle:
            for raw in handle:
                fields = raw.rstrip("\n").split("\t")
                if len(fields) < 2 or not fields[0]:
                    continue
                fields += [""] * (5 - len(fields))
                label = fields[0]
                if label not in rows:
                    order.append(label)
                rows[label] = {
                    "label": label,
                    "status": fields[1],
                    "seconds": fields[2],
                    "log": fields[3],
                    "note": fields[4],
                }
    if plan_path and os.path.isfile(plan_path):
        with open(plan_path, encoding="utf-8", errors="replace") as handle:
            for raw in handle:
                label = raw.strip()
                if label and label not in rows:
                    order.append(label)
                    log = interrupted_log(logs_dir, label)
                    if log:
                        rows[label] = {
                            "label": label,
                            "status": "NO-RESULT",
                            "seconds": "",
                            "log": log,
                            "note": "started but was interrupted before it finished",
                        }
                    else:
                        rows[label] = {"label": label, "status": "NOT-RUN", "seconds": "", "log": "", "note": "never started"}
    return [rows[label] for label in order]


def read_log(path):
    try:
        with open(path, encoding="utf-8", errors="replace") as handle:
            return [ANSI.sub("", line.rstrip("\n")) for line in handle]
    except OSError:
        return []


def count_tests(lines):
    """Sum of the 'All tests' totals in a log: (tests, failures), or None when no test bundle reported."""
    tests = failures = 0
    found = False
    pending = False
    for line in lines:
        if ALL_TESTS.search(line):
            pending = True
            continue
        if pending:
            match = EXECUTED.search(line)
            if match:
                tests += int(match.group(1))
                failures += int(match.group(2))
                found = True
                pending = False
    return (tests, failures) if found else None


def shorten(line, roots):
    text = line.strip()
    for root in roots:
        if root:
            text = text.replace(root.rstrip("/") + "/", "")
    if len(text) > MAX_LINE:
        text = text[: MAX_LINE - 3] + "..."
    return text


def classify(lines):
    """Splits a log into (build error lines, failed test lines), in log order."""
    errors = []
    tests = []
    block = None
    for line in lines:
        stripped = line.strip()
        if stripped in BLOCK_HEADERS:
            block = BLOCK_HEADERS[stripped]
            continue
        if block is not None:
            if stripped and line[:1] in (" ", "\t"):
                (tests if block == "test" else errors).append(stripped)
                continue
            block = None
        if not stripped or stripped.startswith("#"):
            continue
        if TEST_FAILURE.search(line):
            tests.append(stripped)
        elif BUILD_ERROR.search(line):
            errors.append(stripped)
    return errors, tests


def collect_findings(rows, logs_dir, roots):
    """Unique error and failed-test lines from every step that did not pass, tagged with the first step."""
    errors = []
    tests = []
    seen = set()

    def add(bucket, label, text):
        text = shorten(text, roots)
        if text and text not in seen:
            seen.add(text)
            bucket.append("[%s] %s" % (label, text))

    for row in rows:
        if row["status"] == "PASS" or not row["log"]:
            continue
        path = row["log"] if os.path.isabs(row["log"]) else os.path.join(logs_dir, row["log"])
        lines = read_log(path)
        step_errors, step_tests = classify(lines)
        for text in step_errors:
            add(errors, row["label"], text)
        for text in step_tests:
            add(tests, row["label"], text)
        if not step_errors and not step_tests:
            tail = [line for line in lines if line.strip() and not line.startswith("#")][-NOT_OK_TAIL_LINES:]
            for text in tail:
                add(errors, row["label"] + " log tail", text)
    return errors, tests


def cap(errors, tests, max_lines):
    """Keeps both lists within max_lines in total; failed tests keep at least a third of the budget."""
    if len(errors) + len(tests) <= max_lines:
        return errors, tests, 0, 0
    budget = max(max_lines - 2, 0)  # two lines are kept for the "... N more" notes
    test_budget = min(len(tests), max(budget // 3, budget - len(errors)))
    error_budget = min(len(errors), budget - test_budget)
    return errors[:error_budget], tests[:test_budget], len(errors) - error_budget, len(tests) - test_budget


def read_env_file(path):
    values = {}
    if path and os.path.isfile(path):
        with open(path, encoding="utf-8", errors="replace") as handle:
            for raw in handle:
                if "=" in raw and not raw.startswith("#"):
                    key, _, value = raw.rstrip("\n").partition("=")
                    values[key.strip()] = value.strip().strip("'\"")
    return values


def render_summary(rows, errors, tests, hidden_errors, hidden_tests, env, logs_dir):
    out = []
    out.append("=============== FORMLINE iOS CI SUMMARY ===============")
    facts = [
        ("macOS", env.get("FORMLINE_MACOS_VERSION")),
        ("Xcode", env.get("FORMLINE_XCODE_VERSION")),
        ("simulator", env.get("FORMLINE_SIMULATOR")),
        ("XcodeGen", env.get("FORMLINE_XCODEGEN_VERSION")),
    ]
    described = " | ".join("%s %s" % (name, value) for name, value in facts if value)
    if described:
        out.append(described)

    for row in rows:
        counted = None
        if row["log"]:
            path = row["log"] if os.path.isabs(row["log"]) else os.path.join(logs_dir, row["log"])
            counted = count_tests(read_log(path))
        notes = [row["note"]] if row["note"] else []
        if counted is not None:
            notes.append("%d tests, %d failures" % counted)
            if counted[0] == 0:
                notes.append("NO TESTS RAN")
        row["shown_note"] = "; ".join(notes)

    width = min(max([len(r["label"]) for r in rows] + [4]), 40)
    out.append("%-*s  %-9s %6s  %s" % (width, "STEP", "STATUS", "SEC", "NOTE"))
    for row in rows:
        out.append(
            ("%-*s  %-9s %6s  %s" % (width, row["label"], row["status"], row["seconds"], row["shown_note"])).rstrip()
        )

    bad = [r["label"] for r in rows if r["status"] != "PASS"]
    if errors or hidden_errors:
        out.append("--- build / tool errors (unique lines, first step that showed them) ---")
        out.extend(errors)
        if hidden_errors:
            out.append("... %d more error lines not shown (see the uploaded logs)" % hidden_errors)
    if tests or hidden_tests:
        out.append("--- failed tests (unique lines) ---")
        out.extend(tests)
        if hidden_tests:
            out.append("... %d more failed-test lines not shown (see the uploaded logs)" % hidden_tests)

    if not rows:
        out.append("=== RESULT: FAIL - no step recorded a status ===")
    elif bad:
        out.append("=== RESULT: FAIL - %d of %d steps not PASS: %s ===" % (len(bad), len(rows), " ".join(bad)))
    else:
        out.append("=== RESULT: PASS - %d of %d steps passed ===" % (len(rows), len(rows)))
    return out, (bool(rows) and not bad)


# ----------------------------------------------------------------------------------------------------
# Command line
# ----------------------------------------------------------------------------------------------------


def command_pick_xcode(args):
    if args.list:
        for xcode in list_xcodes(args.search_dir):
            print(
                "%s\t%s\t%s\t%s"
                % (xcode["path"], xcode["version_text"], xcode["build"], "prerelease" if xcode["prerelease"] else "stable")
            )
        return 0
    chosen = pick_xcode(args.search_dir)
    if chosen is None:
        print("no stable Xcode*.app found in %s" % args.search_dir, file=sys.stderr)
        return 1
    print("%s\t%s\t%s" % (chosen["path"], chosen["version_text"], chosen["build"]))
    return 0


def command_pick_simulator(args):
    with open(args.devices_json, encoding="utf-8", errors="replace") as handle:
        simctl = extract_json(handle.read())
    chosen = pick_simulator(simctl, args.sdk_version, args.min_version)
    if chosen is None:
        wanted = " on iOS %s or later" % args.min_version if parse_version(args.min_version) else ""
        print("no available iPhone simulator%s in the simctl device list" % wanted, file=sys.stderr)
        return 1
    print("%s\t%s\t%s\t%s" % (chosen["udid"], chosen["name"], chosen["runtime_text"], chosen["state"]))
    return 0


def command_pick_scheme(args):
    package_name = None
    product_names = []
    if args.manifest and os.path.isfile(args.manifest):
        with open(args.manifest, encoding="utf-8", errors="replace") as handle:
            manifest_text = handle.read()
        package_name = manifest_package_name(manifest_text)
        product_names = manifest_product_names(manifest_text)
    try:
        with open(args.list_json, encoding="utf-8", errors="replace") as handle:
            listing = extract_json(handle.read())
    except (OSError, ValueError) as problem:
        # Let xcodebuild have the last word: try the conventional scheme name and let it list the real ones.
        guess = package_name or args.directory_name
        print("could not read the scheme list (%s); guessing '%s'" % (problem, guess), file=sys.stderr)
        if not guess:
            return 1
        print(guess)
        return 0
    scheme = pick_scheme(listing, package_name, args.directory_name, product_names)
    if not scheme:
        print("xcodebuild -list reported no schemes", file=sys.stderr)
        return 1
    print(scheme)
    return 0


def command_summary(args):
    rows = load_status(args.status, args.plan, args.logs)
    roots = [r for r in (args.root or [])]
    errors, tests = collect_findings(rows, args.logs, roots)
    errors, tests, hidden_errors, hidden_tests = cap(errors, tests, args.max_lines)
    lines, passed = render_summary(rows, errors, tests, hidden_errors, hidden_tests, read_env_file(args.env), args.logs)
    text = "\n".join(lines)
    if args.markdown:
        try:
            with open(args.markdown, "a", encoding="utf-8") as handle:
                handle.write("### Formline iOS CI\n\n```text\n" + text + "\n```\n")
        except OSError:
            pass
    print(text)
    return 0 if passed else 1


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    commands = parser.add_subparsers(dest="command", required=True)

    xcode = commands.add_parser("pick-xcode", help="print 'path<TAB>version<TAB>build' of the newest stable Xcode")
    xcode.add_argument("--search-dir", default="/Applications")
    xcode.add_argument("--list", action="store_true", help="list every Xcode found instead")
    xcode.set_defaults(run=command_pick_xcode)

    simulator = commands.add_parser("pick-simulator", help="print 'udid<TAB>name<TAB>os<TAB>state'")
    simulator.add_argument("--devices-json", required=True, help="output of `xcrun simctl list devices available -j`")
    simulator.add_argument("--sdk-version", default=None, help="`xcrun --sdk iphonesimulator --show-sdk-version`")
    simulator.add_argument("--min-version", default=None, help="the app's iOS deployment target; older runtimes are skipped")
    simulator.set_defaults(run=command_pick_simulator)

    scheme = commands.add_parser("pick-scheme", help="print the scheme that tests a package")
    scheme.add_argument("--list-json", required=True, help="output of `xcodebuild -list -json` in the package")
    scheme.add_argument("--manifest", default=None, help="the package's Package.swift")
    scheme.add_argument("--directory-name", default=None)
    scheme.set_defaults(run=command_pick_scheme)

    summary = commands.add_parser("summary", help="print the PASS/FAIL table and the error digest")
    summary.add_argument("--status", required=True)
    summary.add_argument("--logs", required=True)
    summary.add_argument("--plan", default=None, help="labels of every step that should have run")
    summary.add_argument("--env", default=None, help="KEY=VALUE facts about the toolchain")
    summary.add_argument("--root", action="append", help="path prefix to strip from log lines (repeatable)")
    summary.add_argument("--max-lines", type=int, default=400)
    summary.add_argument("--markdown", default=None, help="also append the summary to this file")
    summary.set_defaults(run=command_summary)

    args = parser.parse_args(argv)
    for stream in (sys.stdout, sys.stderr):
        try:  # log lines can hold any bytes; never fail on an ASCII-only console
            stream.reconfigure(encoding="utf-8", errors="replace")
        except (AttributeError, ValueError):
            pass
    return args.run(args)


if __name__ == "__main__":
    sys.exit(main())
