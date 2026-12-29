#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
out="${1:-$PWD/build}"
mkdir -p "$out"
out="$(cd "$out" && pwd)"
app="$out/XOXHUB.app"
cache="${TIDE_CACHE:-$out/.swift-cache}"
mkdir -p "$cache" "$app/Contents/MacOS" "$app/Contents/Resources" "$out/XOXHUB.iconset"
cp Info.plist "$app/Contents/Info.plist"
cp AppIcon.swift.tool "$out/AppIcon.swift"
xcrun swift -module-cache-path "$cache" "$out/AppIcon.swift" "$out/XOXHUB.iconset" "$app/Contents/Resources/XOXHUB.icns"
opts=(-swift-version 5 -target arm64-apple-macosx14.0 -module-cache-path "$cache")
if [[ "$#" -gt 1 && "$2" == "test" ]]; then
  xcrun swiftc "${opts[@]}" -D TESTING *.swift Tests/*.swift -o "$out/Checks"
  "$out/Checks" --tests
else
  xcrun swiftc "${opts[@]}" -O *.swift -o "$app/Contents/MacOS/XOXHUB"
  codesign --force --sign - "$app"
  codesign --verify --strict "$app"
  echo "$app"
fi
