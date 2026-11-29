#!/usr/bin/env bash
#
# Formline: build and test every SwiftPM package with the host toolchain (Linux CI, or a Mac host).
#
#   Scripts/test-linux.sh                  every package: Resources, Packages/*, Tests/PolicyTests (if present)
#   Scripts/test-linux.sh Core GaitKit     only the named packages (folder names; "Resources" and "PolicyTests" too)
#
# The script never stops at the first failure. Each package gets `swift build` and then `swift test`,
# the full output goes to a log file, and a PASS/FAIL table is the last thing printed.
# Exit status: 0 when every package passed, 1 otherwise, 2 for a usage or toolchain problem.
#
# Environment:
#   FORMLINE_LINUX_LOG_DIR      where logs go (default: <Formline>/.build/test-linux, git-ignored)
#   FORMLINE_PACKAGE_TIMEOUT    seconds allowed per swift command when `timeout` exists (default 1800)
#
# Apple-framework code behind `#if os(iOS)` / `#if canImport(SwiftUI)` is NOT compiled here.
# Scripts/ci-ios.sh covers it on macOS.

set -u
set -o pipefail

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$SCRIPT_DIR/.." && pwd)
LOG_DIR=${FORMLINE_LINUX_LOG_DIR:-$ROOT/.build/test-linux}
PER_COMMAND_TIMEOUT=${FORMLINE_PACKAGE_TIMEOUT:-1800}

case "${1:-}" in
  -h|--help)
    awk 'NR > 1 && !/^#/ { exit } NR > 1 { sub(/^# ?/, ""); print }' "$0"
    exit 0
    ;;
esac

# The development container keeps its toolchain here; harmless everywhere else.
if ! command -v swift >/dev/null 2>&1 && [ -x /opt/swift/usr/bin/swift ]; then
  PATH=/opt/swift/usr/bin:$PATH
  export PATH
fi
if ! command -v swift >/dev/null 2>&1; then
  echo "test-linux: no 'swift' on PATH (expected a Swift 6.x toolchain)" >&2
  exit 2
fi

mkdir -p "$LOG_DIR" || { echo "test-linux: cannot create $LOG_DIR" >&2; exit 2; }

# --- which packages -------------------------------------------------------------------------------

# Prints "name<TAB>directory" for every package that exists, in a stable order.
discover_packages() {
  if [ -f "$ROOT/Resources/Package.swift" ]; then
    printf 'Resources\t%s\n' "$ROOT/Resources"
  fi
  local dir
  for dir in "$ROOT"/Packages/*/; do
    [ -d "$dir" ] || continue
    dir=${dir%/}
    printf '%s\t%s\n' "$(basename "$dir")" "$dir"
  done
  if [ -d "$ROOT/Tests/PolicyTests" ]; then
    printf 'PolicyTests\t%s\n' "$ROOT/Tests/PolicyTests"
  fi
}

# Maps one command-line name to "name<TAB>directory" (the directory may not exist; that is reported later).
resolve_package() {
  local name=${1%/}
  case "$name" in
    Resources|FormlineResources) printf 'Resources\t%s\n' "$ROOT/Resources" ;;
    PolicyTests|Tests/PolicyTests) printf 'PolicyTests\t%s\n' "$ROOT/Tests/PolicyTests" ;;
    Packages/*) printf '%s\t%s\n' "$(basename "$name")" "$ROOT/$name" ;;
    *) printf '%s\t%s\n' "$name" "$ROOT/Packages/$name" ;;
  esac
}

PACKAGE_LIST=$LOG_DIR/packages.tsv
: > "$PACKAGE_LIST"
if [ "$#" -gt 0 ]; then
  for arg in "$@"; do
    resolve_package "$arg" >> "$PACKAGE_LIST"
  done
else
  discover_packages >> "$PACKAGE_LIST"
fi

if [ ! -s "$PACKAGE_LIST" ]; then
  echo "test-linux: no packages found under $ROOT" >&2
  exit 2
fi

# --- helpers --------------------------------------------------------------------------------------

# Runs a command in a directory with all output appended to a log file. Never aborts the script.
run_logged() {
  local dir=$1 log=$2
  shift 2
  {
    echo
    echo "\$ (cd $dir && $*)"
  } >> "$log"
  if command -v timeout >/dev/null 2>&1; then
    (cd "$dir" && timeout "$PER_COMMAND_TIMEOUT" "$@") >> "$log" 2>&1
  else
    (cd "$dir" && "$@") >> "$log" 2>&1
  fi
}

# "12 tests, 0 failures" from the last XCTest summary line in a log; "-" when there is none.
test_count() {
  local line
  line=$(grep -E 'Executed [0-9]+ tests?, with [0-9]+ failures?' "$1" 2>/dev/null | tail -n 1)
  if [ -z "$line" ]; then
    echo "-"
    return
  fi
  echo "$line" | sed -E 's/.*Executed ([0-9]+) tests?, with ([0-9]+) failures?.*/\1 tests, \2 failures/'
}

# The lines a reader needs from a failed log: compiler errors and failed tests, de-duplicated and capped.
failure_digest() {
  local log=$1 found
  found=$(grep -E '(: error: |^error: |: fatal error: |Fatal error|Test Case .* failed|Test Suite .* failed|Undefined symbols?|undefined reference|^ld(\.lld)?: |terminated with |[Tt]imed out)' "$log" 2>/dev/null \
    | sed "s#$ROOT/##g" | awk '!seen[$0]++' | head -n 40)
  if [ -n "$found" ]; then
    echo "$found"
  else
    echo "(no recognised error lines; last lines of the log follow)"
    tail -n 15 "$log" | sed "s#$ROOT/##g"
  fi
}

# --- run ------------------------------------------------------------------------------------------

RESULTS=$LOG_DIR/results.tsv
: > "$RESULTS"

echo "Formline package tests"
echo "  root:      $ROOT"
echo "  logs:      $LOG_DIR"
echo "  toolchain: $(swift --version 2>&1 | head -n 1)"
echo "  packages:  $(cut -f1 "$PACKAGE_LIST" | tr '\n' ' ')"
echo

total=0
failed=0
failed_names=""

while IFS=$'\t' read -r name dir; do
  [ -n "$name" ] || continue
  total=$((total + 1))
  log=$LOG_DIR/$name.log
  : > "$log"
  start=$(date +%s)
  build=FAIL
  tests=SKIP
  count=-
  note=""

  if [ ! -f "$dir/Package.swift" ]; then
    note="no Package.swift at ${dir#"$ROOT"/}"
    echo "$note" >> "$log"
  else
    printf '[%s] swift build ... ' "$name"
    if run_logged "$dir" "$log" swift build; then
      build=PASS
      echo "ok"
      printf '[%s] swift test  ... ' "$name"
      if run_logged "$dir" "$log" swift test; then
        tests=PASS
        echo "ok"
      else
        tests=FAIL
        echo "FAILED"
      fi
      count=$(test_count "$log")
    else
      echo "FAILED"
    fi
  fi

  seconds=$(( $(date +%s) - start ))
  if [ "$build" = PASS ] && [ "$tests" = PASS ]; then
    overall=PASS
  else
    overall=FAIL
    failed=$((failed + 1))
    failed_names="$failed_names $name"
  fi
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$name" "$overall" "$build" "$tests" "$count" "$seconds" "$note" >> "$RESULTS"
done < "$PACKAGE_LIST"

# --- report (the table is the last thing printed) ---------------------------------------------------

if [ "$failed" -gt 0 ]; then
  echo
  echo "================ failure details ================"
  while IFS=$'\t' read -r name overall build tests count seconds note; do
    [ "$overall" = FAIL ] || continue
    echo "--- $name (build $build, test $tests) — full log: $LOG_DIR/$name.log"
    if [ -n "$note" ]; then
      echo "$note"
    else
      failure_digest "$LOG_DIR/$name.log"
    fi
  done < "$RESULTS"
fi

echo
echo "================ Formline package results ================"
printf '%-18s %-6s %-6s %-6s %-24s %s\n' PACKAGE RESULT BUILD TEST TESTS SECONDS
while IFS=$'\t' read -r name overall build tests count seconds note; do
  printf '%-18s %-6s %-6s %-6s %-24s %s\n' "$name" "$overall" "$build" "$tests" "$count" "$seconds"
done < "$RESULTS"
echo "----------------------------------------------------------"
if [ "$failed" -gt 0 ]; then
  echo "RESULT: FAIL — $failed of $total packages failed:$failed_names"
  exit 1
fi
echo "RESULT: PASS — $total of $total packages passed"
exit 0
