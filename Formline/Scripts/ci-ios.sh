#!/usr/bin/env bash
#
# Formline: everything the macOS CI job does, runnable on any Mac with Xcode installed.
#
#   Scripts/ci-ios.sh                    every phase, then the summary (same as `all`)
#   Scripts/ci-ios.sh setup              inventory, Xcode + simulator selection, XcodeGen install, generate
#   Scripts/ci-ios.sh packages [Name…]   each local package's tests on the iOS Simulator (default: all)
#   Scripts/ci-ios.sh app                scheme Formline: build-for-testing, then test-without-building
#   Scripts/ci-ios.sh watch              scheme FormlineWatch for the generic watchOS Simulator destination
#   Scripts/ci-ios.sh summary            PASS/FAIL table, then unique compiler errors and failed tests
#
# A phase never stops at the first failure. Every step writes its complete output to a log file,
# records PASS / FAIL / TIMEOUT / SKIP in status.tsv, and the phase exits non-zero if any step failed.
# The summary adds two more: NOT-RUN (planned, never started) and NO-RESULT (started, then the job was
# stopped before the step could record how it ended; the tail of its log is shown).
#
# Output (git-ignored), under ${FORMLINE_CI_DIR:-<Formline>/DerivedData/ci}:
#   logs/<step>.log   results/<step>.xcresult   status.tsv   plan.txt   toolchain.env   derived/
#
# Environment overrides:
#   FORMLINE_XCODE            path of the Xcode.app to use (default: newest stable in /Applications)
#   FORMLINE_XCODE_SEARCH_DIR folder searched for Xcode*.app bundles (default: /Applications)
#   FORMLINE_SIMULATOR_UDID   simulator to use (default: picked from `xcrun simctl list devices available -j`)
#   FORMLINE_MIN_IOS          oldest simulator runtime to accept (default: the iOS deployment target in project.yml)
#   FORMLINE_CI_DIR           where logs and results go
#   FORMLINE_PACKAGE_TIMEOUT, FORMLINE_APP_BUILD_TIMEOUT, FORMLINE_APP_TEST_TIMEOUT,
#   FORMLINE_WATCH_TIMEOUT    seconds before a step is stopped and marked TIMEOUT
#
# Written for the bash 3.2 that ships with macOS: no associative arrays, no mapfile, no ${var,,}.
# The decisions (which Xcode, which simulator, which scheme, what goes in the summary) live in
# Scripts/lib/ci_ios_tools.py, which is unit-tested on any machine.

set -u
set -o pipefail

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$SCRIPT_DIR/.." && pwd)
REPO_ROOT=$(cd "$ROOT/.." && pwd)
TOOLS=$SCRIPT_DIR/lib/ci_ios_tools.py

CI_DIR=${FORMLINE_CI_DIR:-$ROOT/DerivedData/ci}
LOGS_DIR=$CI_DIR/logs
RESULTS_DIR=$CI_DIR/results
DERIVED_DIR=$CI_DIR/derived
SCHEMES_DIR=$CI_DIR/schemes
STATUS_FILE=$CI_DIR/status.tsv
PLAN_FILE=$CI_DIR/plan.txt
ENV_FILE=$CI_DIR/toolchain.env

PACKAGE_TIMEOUT=${FORMLINE_PACKAGE_TIMEOUT:-1200}
APP_BUILD_TIMEOUT=${FORMLINE_APP_BUILD_TIMEOUT:-2400}
APP_TEST_TIMEOUT=${FORMLINE_APP_TEST_TIMEOUT:-1800}
WATCH_TIMEOUT=${FORMLINE_WATCH_TIMEOUT:-1500}
SETUP_TIMEOUT=900

REQUESTED_XCODE=${FORMLINE_XCODE:-}
XCODE_SEARCH_DIR=${FORMLINE_XCODE_SEARCH_DIR:-/Applications}
REQUESTED_SIMULATOR=${FORMLINE_SIMULATOR_UDID:-}

PHASE_FAILURES=0
PERSIST_FACTS=1
STEP_RC=0
STEP_SECONDS=0
STEP_STATUS=PASS

# --- small helpers ----------------------------------------------------------------------------------

say() { printf '%s\n' "$*"; }

die() {
  printf 'ci-ios: %s\n' "$*" >&2
  exit 2
}

group_start() {
  if [ -n "${GITHUB_ACTIONS:-}" ]; then
    printf '::group::%s\n' "$1"
  else
    printf '\n=== %s ===\n' "$1"
  fi
}

group_end() {
  if [ -n "${GITHUB_ACTIONS:-}" ]; then
    printf '::endgroup::\n'
  fi
}

tools() { "$PYTHON" -B "$TOOLS" "$@"; }

# Adds a step to the list of steps this run is expected to report.
plan() { printf '%s\n' "$1" >> "$PLAN_FILE"; }

# record <label> <status> <seconds> <log file name or ""> <note>
record() {
  printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" "$5" >> "$STATUS_FILE"
  if [ "$2" != PASS ]; then
    PHASE_FAILURES=$((PHASE_FAILURES + 1))
  fi
  printf '%-8s %s (%ss) %s\n' "$2" "$1" "$3" "$5"
}

# Remembers a fact about the toolchain for later phases and for the summary. Appended, so the last value wins.
set_fact() {
  local value
  [ "$PERSIST_FACTS" -eq 1 ] || return 0
  value=$(printf '%s' "$2" | tr -d "'" | tr '\n' ' ')
  printf "%s='%s'\n" "$1" "$value" >> "$ENV_FILE"
}

# Keeps an earlier result bundle instead of deleting it: xcodebuild refuses to overwrite one.
move_aside() {
  if [ -e "$1" ]; then
    mv "$1" "$1.previous-$(date +%s)"
  fi
}

# run_logged <label> <timeout seconds> <directory> <command…>
# Runs the command with all output in logs/<label>.log. Sets STEP_RC, STEP_SECONDS and STEP_STATUS
# (PASS, FAIL or TIMEOUT). Never exits the script.
run_logged() {
  local label=$1 limit=$2 dir=$3
  shift 3
  local log=$LOGS_DIR/$label.log
  local started pid watchdog
  started=$(date +%s)
  {
    echo "# step: $label"
    echo "# directory: $dir"
    echo "# command: $*"
    echo "# started: $(date -u '+%Y-%m-%dT%H:%M:%SZ')"
  } > "$log"

  (cd "$dir" && exec "$@") >> "$log" 2>&1 &
  pid=$!
  # Watchdog: a hung simulator or build must not eat the whole job.
  (sleep "$limit" && kill -TERM "$pid" && sleep 20 && kill -KILL "$pid") > /dev/null 2>&1 &
  watchdog=$!

  wait "$pid" 2> /dev/null
  STEP_RC=$?
  pkill -P "$watchdog" > /dev/null 2>&1
  kill "$watchdog" > /dev/null 2>&1
  wait "$watchdog" 2> /dev/null

  STEP_SECONDS=$(($(date +%s) - started))
  STEP_STATUS=PASS
  if [ "$STEP_RC" -ne 0 ]; then
    STEP_STATUS=FAIL
    if [ "$STEP_SECONDS" -ge "$limit" ]; then
      STEP_STATUS=TIMEOUT
    fi
  fi
  echo "# finished: $STEP_STATUS, exit $STEP_RC, ${STEP_SECONDS}s" >> "$log"
  return 0
}

# run_step <label> <timeout seconds> <directory> <note> <command…>
# run_logged plus a status row; on failure the end of the log is echoed so it is visible in the job log.
run_step() {
  local label=$1 limit=$2 dir=$3 note=$4
  shift 4
  say ">>> $label: $*"
  run_logged "$label" "$limit" "$dir" "$@"
  if [ "$STEP_STATUS" = TIMEOUT ]; then
    note="${note:+$note; }stopped after ${limit}s"
  elif [ "$STEP_STATUS" = FAIL ]; then
    note="${note:+$note; }exit $STEP_RC"
  fi
  record "$label" "$STEP_STATUS" "$STEP_SECONDS" "$label.log" "$note"
  if [ "$STEP_STATUS" != PASS ]; then
    group_start "$label: last lines of logs/$label.log"
    tail -n 40 "$LOGS_DIR/$label.log"
    group_end
  fi
  return 0
}

# --- toolchain --------------------------------------------------------------------------------------

select_xcode() {
  local chosen path
  if [ -n "$REQUESTED_XCODE" ]; then
    path=${REQUESTED_XCODE%/}
    say "Using FORMLINE_XCODE=$path"
    DEVELOPER_DIR=$path/Contents/Developer
  elif chosen=$(tools pick-xcode --search-dir "$XCODE_SEARCH_DIR" 2> "$CI_DIR/pick-xcode.err"); then
    path=$(printf '%s\n' "$chosen" | cut -f1)
    say "Newest stable Xcode: $(printf '%s\n' "$chosen" | tr '\t' ' ')"
    DEVELOPER_DIR=$path/Contents/Developer
  else
    say "The picker found no stable Xcode ($(tr '\n' ' ' < "$CI_DIR/pick-xcode.err")); keeping the active developer directory."
    DEVELOPER_DIR=${DEVELOPER_DIR:-$(xcode-select -p 2> /dev/null)}
  fi
  if [ -z "$DEVELOPER_DIR" ] || [ ! -d "$DEVELOPER_DIR" ]; then
    say "Developer directory does not exist: '${DEVELOPER_DIR}'"
    unset DEVELOPER_DIR
    return 1
  fi
  export DEVELOPER_DIR
  set_fact DEVELOPER_DIR "$DEVELOPER_DIR"
  local version
  version=$(xcodebuild -version 2> /dev/null | sed -e 's/^Xcode //' -e 's/^Build version \(.*\)$/(\1)/' | tr '\n' ' ' | sed 's/ *$//')
  set_fact FORMLINE_XCODE_VERSION "$version"
  [ -n "$version" ]
}

# The iOS deployment target in project.yml (options.deploymentTarget.iOS). Nothing built for it can be
# installed on an older simulator runtime, so the picker must not choose one. Prints nothing if not found.
ios_deployment_target() {
  awk '
    /^[[:space:]]+deploymentTarget:/ { inside = 1; next }
    inside && /^[[:space:]]+iOS:/ { sub(/#.*$/, ""); gsub(/[^0-9.]/, ""); print; exit }
    inside && !/^[[:space:]]+[A-Za-z]+:/ { inside = 0 }
  ' "$ROOT/project.yml" 2> /dev/null
}

select_simulator() {
  local devices=$CI_DIR/simctl-devices.json sdk chosen minimum
  if [ -n "$REQUESTED_SIMULATOR" ]; then
    say "Using FORMLINE_SIMULATOR_UDID=$REQUESTED_SIMULATOR"
    FORMLINE_SIMULATOR_UDID=$REQUESTED_SIMULATOR
    set_fact FORMLINE_SIMULATOR_UDID "$FORMLINE_SIMULATOR_UDID"
    set_fact FORMLINE_SIMULATOR "$FORMLINE_SIMULATOR_UDID (given)"
    return 0
  fi
  if ! xcrun simctl list devices available -j > "$devices"; then
    say "xcrun simctl list devices failed"
    return 1
  fi
  sdk=$(xcrun --sdk iphonesimulator --show-sdk-version 2> /dev/null)
  minimum=${FORMLINE_MIN_IOS:-$(ios_deployment_target)}
  say "iOS Simulator SDK of the selected Xcode: ${sdk:-unknown}; oldest runtime accepted: iOS ${minimum:-any}"
  if ! chosen=$(tools pick-simulator --devices-json "$devices" --sdk-version "$sdk" --min-version "$minimum"); then
    say "No available iPhone simulator${minimum:+ on iOS $minimum or later}. Create one in Xcode > Settings > Components, or set FORMLINE_SIMULATOR_UDID."
    return 1
  fi
  FORMLINE_SIMULATOR_UDID=$(printf '%s\n' "$chosen" | cut -f1)
  local name os
  name=$(printf '%s\n' "$chosen" | cut -f2)
  os=$(printf '%s\n' "$chosen" | cut -f3)
  say "Simulator: $name (iOS $os) $FORMLINE_SIMULATOR_UDID"
  set_fact FORMLINE_SIMULATOR_UDID "$FORMLINE_SIMULATOR_UDID"
  set_fact FORMLINE_SIMULATOR "$name (iOS $os)"
  return 0
}

# Later phases reuse what `setup` chose; run on their own they choose for themselves.
ensure_toolchain() {
  local have_xcode=0 have_simulator=0
  if [ -s "$ENV_FILE" ]; then
    # shellcheck disable=SC1090
    . "$ENV_FILE"
    if grep -q '^DEVELOPER_DIR=' "$ENV_FILE"; then have_xcode=1; fi
    if grep -q '^FORMLINE_SIMULATOR_UDID=' "$ENV_FILE"; then have_simulator=1; fi
  fi
  # An override applies to this invocation only; it is not written back for later runs.
  if [ "$have_xcode" -eq 0 ] || [ ! -d "${DEVELOPER_DIR:-/nonexistent}" ]; then
    select_xcode || say "warning: could not select an Xcode"
  elif [ -n "$REQUESTED_XCODE" ]; then
    PERSIST_FACTS=0
    select_xcode || say "warning: could not use FORMLINE_XCODE"
    PERSIST_FACTS=1
  fi
  if [ -n "${DEVELOPER_DIR:-}" ]; then
    export DEVELOPER_DIR
  fi
  if [ "$have_simulator" -eq 0 ] || [ -z "${FORMLINE_SIMULATOR_UDID:-}" ]; then
    select_simulator || say "warning: could not select a simulator"
  elif [ -n "$REQUESTED_SIMULATOR" ]; then
    PERSIST_FACTS=0
    select_simulator || say "warning: could not use FORMLINE_SIMULATOR_UDID"
    PERSIST_FACTS=1
  fi
  DESTINATION="platform=iOS Simulator,id=${FORMLINE_SIMULATOR_UDID:-none}"
}

# --- package list -----------------------------------------------------------------------------------

# Prints "name<TAB>directory" for every local package: Resources, then each folder under Packages/.
discover_packages() {
  local dir
  if [ -f "$ROOT/Resources/Package.swift" ]; then
    printf 'Resources\t%s\n' "$ROOT/Resources"
  fi
  for dir in "$ROOT"/Packages/*/; do
    [ -d "$dir" ] || continue
    dir=${dir%/}
    printf '%s\t%s\n' "$(basename "$dir")" "$dir"
  done
}

resolve_package() {
  local name=${1%/}
  case "$name" in
    Resources | FormlineResources) printf 'Resources\t%s\n' "$ROOT/Resources" ;;
    PolicyTests | Tests/PolicyTests) printf 'PolicyTests\t%s\n' "$ROOT/Tests/PolicyTests" ;;
    Packages/*) printf '%s\t%s\n' "$(basename "$name")" "$ROOT/$name" ;;
    *) printf '%s\t%s\n' "$name" "$ROOT/Packages/$name" ;;
  esac
}

# Writes the "name<TAB>directory" list for this run (all packages, or just the named ones).
write_package_list() {
  local list=$1 name
  shift
  : > "$list"
  if [ "$#" -gt 0 ]; then
    for name in "$@"; do
      resolve_package "$name" >> "$list"
    done
  else
    discover_packages >> "$list"
  fi
  cut -f1 "$list" | sed 's/^/pkg-/' >> "$PLAN_FILE"
}

# --- phases -----------------------------------------------------------------------------------------

# phase_setup [package names…]  (the names only decide which package steps are expected later)
phase_setup() {
  # A new run: start the bookkeeping files again (truncate, never delete).
  : > "$STATUS_FILE"
  : > "$PLAN_FILE"
  : > "$ENV_FILE"
  plan setup-inventory
  plan setup-xcode
  plan setup-tools-selftest
  plan setup-simulator
  plan setup-xcodegen
  plan xcodegen-generate
  write_package_list "$CI_DIR/packages.tsv" ${1+"$@"}
  plan app-build-for-testing
  plan app-test
  plan watch-build

  local started
  started=$(date +%s)
  group_start "Inventory (before selecting an Xcode)"
  {
    echo "--- sw_vers"
    sw_vers
    echo "--- hardware"
    uname -m
    sysctl -n hw.ncpu hw.memsize 2> /dev/null
    echo "--- disk"
    df -h "$ROOT"
    echo "--- $XCODE_SEARCH_DIR/Xcode*.app"
    ls -ld "$XCODE_SEARCH_DIR"/Xcode*.app
    echo "--- Xcode bundles: path, version, build, kind"
    tools pick-xcode --list --search-dir "$XCODE_SEARCH_DIR"
    echo "--- active developer directory"
    xcode-select -p
    echo "--- xcodebuild -version (image default)"
    xcodebuild -version
    echo "--- swift --version (image default)"
    swift --version
  } 2>&1 | tee "$LOGS_DIR/setup-inventory.log"
  group_end
  set_fact FORMLINE_MACOS_VERSION "$(sw_vers -productVersion 2> /dev/null) ($(sw_vers -buildVersion 2> /dev/null))"
  if command -v xcodebuild > /dev/null 2>&1; then
    record setup-inventory PASS "$(($(date +%s) - started))" setup-inventory.log ""
  else
    record setup-inventory FAIL "$(($(date +%s) - started))" setup-inventory.log "xcodebuild not found"
  fi

  started=$(date +%s)
  group_start "Select the newest stable Xcode"
  local xcode_ok=1
  {
    if select_xcode; then
      xcode_ok=0
      echo "--- DEVELOPER_DIR=$DEVELOPER_DIR"
      echo "--- xcodebuild -version (selected)"
      xcodebuild -version
      echo "--- swift --version (selected)"
      xcrun swift --version
      echo "--- first-launch status"
      if xcodebuild -checkFirstLaunchStatus < /dev/null; then
        echo "first-launch tasks already done"
      elif sudo -n true 2> /dev/null; then
        # Hosted runners have passwordless sudo; a developer machine is never asked for a password here.
        echo "first-launch tasks pending; running xcodebuild -runFirstLaunch with sudo"
        sudo -n env DEVELOPER_DIR="$DEVELOPER_DIR" xcodebuild -runFirstLaunch < /dev/null \
          || echo "runFirstLaunch did not complete (continuing)"
      else
        echo "first-launch tasks pending; trying xcodebuild -runFirstLaunch"
        xcodebuild -runFirstLaunch < /dev/null || echo "runFirstLaunch did not complete (continuing)"
      fi
      echo "--- SDKs"
      xcodebuild -showsdks
      echo "--- simulator runtimes"
      xcrun simctl list runtimes
      echo "--- available simulator devices"
      xcrun simctl list devices available
    else
      echo "Xcode selection failed"
    fi
  } > "$LOGS_DIR/setup-xcode.log" 2>&1
  cat "$LOGS_DIR/setup-xcode.log"
  group_end
  # The braces above ran in this shell (a redirected group is not a subshell), so DEVELOPER_DIR is set here.
  if [ "$xcode_ok" -eq 0 ]; then
    record setup-xcode PASS "$(($(date +%s) - started))" setup-xcode.log "$(xcodebuild -version 2> /dev/null | tr '\n' ' ')"
  else
    record setup-xcode FAIL "$(($(date +%s) - started))" setup-xcode.log "no usable Xcode"
  fi

  run_step setup-tools-selftest 300 "$ROOT" "$("$PYTHON" --version 2>&1)" "$PYTHON" -B "$SCRIPT_DIR/lib/test_ci_ios_tools.py"

  started=$(date +%s)
  # The function call is only redirected, not run in a subshell, so the variable it sets is visible here.
  if select_simulator > "$LOGS_DIR/setup-simulator-pick.log" 2>&1; then
    cat "$LOGS_DIR/setup-simulator-pick.log"
    run_step setup-simulator "$SETUP_TIMEOUT" "$ROOT" "$(tail -n 1 "$LOGS_DIR/setup-simulator-pick.log")" \
      xcrun simctl bootstatus "$FORMLINE_SIMULATOR_UDID" -b
  else
    cat "$LOGS_DIR/setup-simulator-pick.log"
    record setup-simulator FAIL "$(($(date +%s) - started))" setup-simulator-pick.log "no simulator selected"
  fi

  run_step setup-xcodegen "$SETUP_TIMEOUT" "$ROOT" "" bash "$SCRIPT_DIR/bootstrap.sh" --install-only
  local xcodegen_version
  xcodegen_version=$(xcodegen --version 2> /dev/null | tail -n 1 | sed 's/^Version: *//')
  say "XcodeGen version: ${xcodegen_version:-not installed}"
  set_fact FORMLINE_XCODEGEN_VERSION "${xcodegen_version:-not installed}"
  run_step xcodegen-generate "$SETUP_TIMEOUT" "$ROOT" "" bash "$SCRIPT_DIR/bootstrap.sh" --no-install
  if [ -d "$ROOT/Formline.xcodeproj" ]; then
    xcodebuild -list -project "$ROOT/Formline.xcodeproj" 2>&1 | tee "$LOGS_DIR/xcodegen-project-list.log"
  fi
}

# test_package <name> <directory>
test_package() {
  local name=$1 dir=$2
  local label=pkg-$name
  local listing=$SCHEMES_DIR/$name.json scheme

  if [ ! -f "$dir/Package.swift" ]; then
    record "$label" FAIL 0 "" "no Package.swift in ${dir#"$ROOT"/}"
    return 0
  fi

  # The scheme is discovered, not assumed: one-product packages get "<Name>", others "<Name>-Package".
  : > "$listing"
  # shellcheck disable=SC2016  # $1 is expanded by the inner sh, which receives the path as its argument
  run_logged "$label.schemes" 600 "$dir" /bin/sh -c 'xcodebuild -list -json > "$1"' sh "$listing"
  # If the listing failed or is unreadable the picker falls back to the package's own name, so that
  # xcodebuild itself reports what is wrong (and which schemes exist) in the step log.
  if ! scheme=$(tools pick-scheme --list-json "$listing" --manifest "$dir/Package.swift" \
    --directory-name "$(basename "$dir")" 2>> "$LOGS_DIR/$label.schemes.log"); then
    record "$label" FAIL "$STEP_SECONDS" "$label.schemes.log" "no scheme found"
    return 0
  fi
  local note="scheme $scheme"
  if [ "$STEP_STATUS" != PASS ]; then
    note="$note (guessed; xcodebuild -list: exit $STEP_RC)"
  fi

  move_aside "$RESULTS_DIR/$label.xcresult"
  run_step "$label" "$PACKAGE_TIMEOUT" "$dir" "$note" \
    xcodebuild test \
    -scheme "$scheme" \
    -destination "$DESTINATION" \
    -derivedDataPath "$DERIVED_DIR/$label" \
    -resultBundlePath "$RESULTS_DIR/$label.xcresult" \
    -parallel-testing-enabled NO \
    CODE_SIGNING_ALLOWED=NO
}

phase_packages() {
  local list=$CI_DIR/packages.tsv name dir
  write_package_list "$list" ${1+"$@"}
  if [ ! -s "$list" ]; then
    record packages FAIL 0 "" "no packages found under ${ROOT#"$REPO_ROOT"/}"
    return 0
  fi
  say "Packages: $(cut -f1 "$list" | tr '\n' ' ')"
  say "Destination: $DESTINATION"
  while IFS=$'\t' read -r name dir; do
    [ -n "$name" ] || continue
    test_package "$name" "$dir" < /dev/null
  done < "$list"
}

phase_app() {
  plan app-build-for-testing
  plan app-test
  if [ ! -d "$ROOT/Formline.xcodeproj" ]; then
    record app-build-for-testing FAIL 0 "" "Formline.xcodeproj is missing (did xcodegen generate succeed?)"
    record app-test SKIP 0 "" "no project"
    return 0
  fi
  move_aside "$RESULTS_DIR/app-build-for-testing.xcresult"
  run_step app-build-for-testing "$APP_BUILD_TIMEOUT" "$ROOT" "scheme Formline" \
    xcodebuild build-for-testing \
    -project Formline.xcodeproj \
    -scheme Formline \
    -destination "$DESTINATION" \
    -derivedDataPath "$DERIVED_DIR/app" \
    -resultBundlePath "$RESULTS_DIR/app-build-for-testing.xcresult"
  if [ "$STEP_STATUS" != PASS ]; then
    record app-test SKIP 0 "" "build-for-testing did not pass"
    return 0
  fi
  move_aside "$RESULTS_DIR/app-test.xcresult"
  run_step app-test "$APP_TEST_TIMEOUT" "$ROOT" "unit + UI tests" \
    xcodebuild test-without-building \
    -project Formline.xcodeproj \
    -scheme Formline \
    -destination "$DESTINATION" \
    -derivedDataPath "$DERIVED_DIR/app" \
    -resultBundlePath "$RESULTS_DIR/app-test.xcresult" \
    -parallel-testing-enabled NO
}

phase_watch() {
  plan watch-build
  if [ ! -d "$ROOT/Formline.xcodeproj" ]; then
    record watch-build FAIL 0 "" "Formline.xcodeproj is missing (did xcodegen generate succeed?)"
    return 0
  fi
  run_step watch-build "$WATCH_TIMEOUT" "$ROOT" "scheme FormlineWatch" \
    xcodebuild build \
    -project Formline.xcodeproj \
    -scheme FormlineWatch \
    -destination "generic/platform=watchOS Simulator" \
    -derivedDataPath "$DERIVED_DIR/watch" \
    CODE_SIGNING_ALLOWED=NO
}

phase_summary() {
  if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
    tools summary --status "$STATUS_FILE" --plan "$PLAN_FILE" --logs "$LOGS_DIR" --env "$ENV_FILE" \
      --root "$ROOT" --root "$REPO_ROOT" --max-lines 400 --markdown "$GITHUB_STEP_SUMMARY"
  else
    tools summary --status "$STATUS_FILE" --plan "$PLAN_FILE" --logs "$LOGS_DIR" --env "$ENV_FILE" \
      --root "$ROOT" --root "$REPO_ROOT" --max-lines 400
  fi
}

# --- main -------------------------------------------------------------------------------------------

PHASE=${1:-all}
if [ "$#" -gt 0 ]; then
  shift
fi

case "$PHASE" in
  -h | --help | help)
    awk 'NR > 1 && !/^#/ { exit } NR > 1 { sub(/^# ?/, ""); print }' "$0"
    exit 0
    ;;
  all | setup | packages | app | watch | summary) ;;
  *) die "unknown phase '$PHASE' (try --help)" ;;
esac

PYTHON=${FORMLINE_PYTHON:-python3}
if ! command -v "$PYTHON" > /dev/null 2>&1; then
  PYTHON=/usr/bin/python3
fi
command -v "$PYTHON" > /dev/null 2>&1 || die "python3 is required (it ships with the Xcode command line tools)"
[ -f "$TOOLS" ] || die "missing $TOOLS"

if [ "$PHASE" != summary ] && [ "$(uname -s)" != Darwin ] && [ -z "${FORMLINE_CI_ALLOW_NON_DARWIN:-}" ]; then
  die "the '$PHASE' phase needs macOS with Xcode. On Linux use Scripts/test-linux.sh."
fi

mkdir -p "$LOGS_DIR" "$RESULTS_DIR" "$DERIVED_DIR" "$SCHEMES_DIR" || die "cannot create $CI_DIR"
touch "$STATUS_FILE" "$PLAN_FILE" "$ENV_FILE"
export NSUnbufferedIO=YES

case "$PHASE" in
  all)
    phase_setup ${1+"$@"}
    ensure_toolchain
    phase_packages ${1+"$@"}
    phase_app
    phase_watch
    phase_summary
    exit $?
    ;;
  setup)
    phase_setup ${1+"$@"}
    ;;
  packages)
    ensure_toolchain
    phase_packages ${1+"$@"}
    ;;
  app)
    ensure_toolchain
    phase_app
    ;;
  watch)
    ensure_toolchain
    phase_watch
    ;;
  summary)
    phase_summary
    exit $?
    ;;
esac

if [ "$PHASE_FAILURES" -gt 0 ]; then
  say "ci-ios: $PHASE finished with $PHASE_FAILURES step(s) not PASS"
  exit 1
fi
say "ci-ios: $PHASE finished, every step passed"
exit 0
