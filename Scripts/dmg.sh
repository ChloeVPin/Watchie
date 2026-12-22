#!/bin/bash
# Builds the universal Release app and packs it as Watchie.dmg with its checksum.
# Usage: bash Scripts/dmg.sh [output folder, work by default]
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p "${1:-work}"
out=$(cd "${1:-work}" && pwd)
app="$out/Build/Build/Products/Release/Watchie.app"

fail() {
  echo "$1" >&2
  exit 1
}

xcodebuild -quiet -project Watchie.xcodeproj -scheme Watchie -derivedDataPath "$out/Build" \
  -configuration Release -destination 'generic/platform=macOS' \
  ONLY_ACTIVE_ARCH=NO ARCHS='arm64 x86_64' build

codesign --verify --deep --strict "$app"
for arch in arm64 x86_64; do
  lipo "$app/Contents/MacOS/Watchie" -verify_arch "$arch" || fail "The app lacks $arch. Not packed."
  signature=$(codesign -d -a "$arch" -v --entitlements - "$app" 2>&1)
  if grep -q get-task-allow <<<"$signature"; then
    fail "The $arch app carries the debugging entitlement get-task-allow. Not packed."
  fi
  grep -q 'flags=.*runtime' <<<"$signature" ||
    fail "The $arch app lacks the hardened runtime. Not packed."
done

stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
ditto "$app" "$stage/Watchie.app"
ln -s /Applications "$stage/Applications"
cp Scripts/dmg.DS_Store "$stage/.DS_Store" # Finder window size and icon positions
rm -f "$out/Watchie.dmg" "$out/Watchie.dmg.sha256"
hdiutil create -quiet -volname Watchie -srcfolder "$stage" -fs HFS+ -format UDZO "$out/Watchie.dmg"
cd "$out"
shasum -a 256 Watchie.dmg | tee Watchie.dmg.sha256
