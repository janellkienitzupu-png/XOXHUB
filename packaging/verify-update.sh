#!/bin/bash
# Run after installing and launching the update. Last step shows one test banner.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
app="${1:-$HOME/Applications/XOXHUB.app}"
build="${2:-$root/XOXHUB/build}"
checks="$build/Checks"
test -x "$checks"
codesign --verify --deep --strict "$app"
test "$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")" = "$(plutil -extract CFBundleShortVersionString raw "$root/XOXHUB/Info.plist")"
scratch="$(mktemp -d /private/tmp/tide-test-XXXXXXXX)"
(
    cd "$scratch"
    export TIDE_TEMP_ROOT="$scratch"
    "$checks" --tests
    "$checks" --signal-test "$app/Contents/MacOS/XOXHUB"
    "$checks" --verify
)
xcrun swift -module-cache-path "${TIDE_CACHE:-$build/.swift-cache}" "$root/packaging/check-toast.swift" "$app"
