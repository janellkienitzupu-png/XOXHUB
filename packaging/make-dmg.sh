#!/bin/bash
# Build a two-item Finder installer in an isolated directory.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
app="${1:-$root/XOXHUB/build/XOXHUB.app}"
out="${2:-$root/dist}"
version="$(/usr/bin/plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")"
name="XOXHUB-$version-arm64.dmg"
/usr/bin/codesign --verify --deep --strict "$app"
mkdir -p "$out"
stage="$(mktemp -d "${TMPDIR:-/tmp}/xoxhub-dmg.XXXXXXXX")"
trap 'rm -rf "$stage"' EXIT
mkdir "$stage/disk"
/usr/bin/ditto --norsrc --noextattr --noacl "$app" "$stage/disk/XOXHUB.app"
ln -s /Applications "$stage/disk/Applications"
/usr/bin/hdiutil create -ov -fs HFS+ -format UDZO -volname XOXHUB -srcfolder "$stage/disk" "$stage/$name"
/usr/bin/hdiutil verify "$stage/$name"
mv "$stage/$name" "$out/$name"
(cd "$out" && /usr/bin/shasum -a 256 "$name" > "$name.sha256" && /usr/bin/shasum -a 256 -c "$name.sha256")
