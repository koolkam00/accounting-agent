#!/usr/bin/env bash
#
# Formline: install XcodeGen if it is missing, then generate Formline.xcodeproj from project.yml.
#
#   Scripts/bootstrap.sh                 install XcodeGen with Homebrew when missing, then generate
#   Scripts/bootstrap.sh --no-install    generate only; fail if XcodeGen is not installed
#   Scripts/bootstrap.sh --install-only  make sure XcodeGen is installed and print its version
#   Scripts/bootstrap.sh --check         only verify the files project.yml points at (no Xcode needed)
#
# The generated Formline.xcodeproj, App/Info.plist and WatchApp/Info.plist are git-ignored:
# project.yml is the source of truth. Run this again after changing project.yml or adding files.

set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$SCRIPT_DIR/.." && pwd)
SPEC=$ROOT/project.yml

fail() {
  printf 'bootstrap: %s\n' "$*" >&2
  exit 1
}

# Every `path:` listed under the top-level `packages:` key of project.yml.
package_paths() {
  awk '
    /^packages:/ { inside = 1; next }
    inside && /^[^[:space:]#]/ { inside = 0 }
    inside && /^[[:space:]]+path:[[:space:]]*/ {
      sub(/^[[:space:]]+path:[[:space:]]*/, "")
      sub(/[[:space:]]*(#.*)?$/, "")
      print
    }
  ' "$SPEC"
}

# XcodeGen stops at the first missing path; this lists all of them at once, in plain words.
check_inputs() {
  local problems=0 path count=0
  [ -f "$SPEC" ] || fail "missing $SPEC"

  while IFS= read -r path; do
    [ -n "$path" ] || continue
    count=$((count + 1))
    if [ ! -f "$ROOT/$path/Package.swift" ]; then
      echo "error: package '$path' has no Package.swift (project.yml lists it under packages:)" >&2
      problems=$((problems + 1))
    fi
  done << EOF
$(package_paths)
EOF
  if [ "$count" -eq 0 ]; then
    echo "error: found no package paths in project.yml" >&2
    problems=$((problems + 1))
  fi

  for path in App WatchApp Tests/AppTests UITests; do
    if [ ! -d "$ROOT/$path" ]; then
      echo "error: source folder '$path' is missing" >&2
      problems=$((problems + 1))
    fi
  done
  for path in App/Formline.entitlements App/PrivacyInfo.xcprivacy Resources/Formline.storekit; do
    if [ ! -f "$ROOT/$path" ]; then
      echo "error: file '$path' is missing" >&2
      problems=$((problems + 1))
    fi
  done

  if [ "$problems" -gt 0 ]; then
    fail "$problems problem(s) found; XcodeGen would not be able to generate the project"
  fi
  echo "bootstrap: project.yml inputs are present ($count packages)"
}

install_xcodegen() {
  if command -v xcodegen > /dev/null 2>&1; then
    return 0
  fi
  [ "$(uname -s)" = Darwin ] || fail "XcodeGen is not installed. The Xcode project can only be built on macOS; on Linux use Scripts/test-linux.sh."
  command -v brew > /dev/null 2>&1 || fail "XcodeGen is not installed and Homebrew was not found. See https://github.com/yonaskolb/XcodeGen#installing (brew install xcodegen)."
  echo "bootstrap: installing XcodeGen with Homebrew"
  if ! HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_INSTALL_CLEANUP=1 HOMEBREW_NO_ENV_HINTS=1 brew install xcodegen; then
    echo "bootstrap: first attempt did not work; refreshing Homebrew and trying once more"
    brew update
    HOMEBREW_NO_INSTALL_CLEANUP=1 HOMEBREW_NO_ENV_HINTS=1 brew install xcodegen
  fi
  command -v xcodegen > /dev/null 2>&1 || fail "brew install xcodegen finished but 'xcodegen' is not on PATH"
}

print_version() {
  echo "bootstrap: XcodeGen $(xcodegen --version 2>&1 | tail -n 1) at $(command -v xcodegen)"
}

generate() {
  check_inputs
  print_version
  (cd "$ROOT" && xcodegen generate --spec project.yml)
  [ -d "$ROOT/Formline.xcodeproj" ] || fail "xcodegen reported success but Formline.xcodeproj does not exist"
  echo "bootstrap: generated $ROOT/Formline.xcodeproj"
  echo "bootstrap: open it in Xcode, or run Scripts/ci-ios.sh to build and test from the command line"
}

case "${1:-}" in
  "")
    install_xcodegen
    generate
    ;;
  --no-install)
    command -v xcodegen > /dev/null 2>&1 || fail "XcodeGen is not installed (run Scripts/bootstrap.sh without --no-install)"
    generate
    ;;
  --install-only)
    install_xcodegen
    print_version
    ;;
  --check)
    check_inputs
    ;;
  -h | --help)
    awk 'NR > 1 && !/^#/ { exit } NR > 1 { sub(/^# ?/, ""); print }' "$0"
    ;;
  *)
    fail "unknown option '$1' (try --help)"
    ;;
esac
