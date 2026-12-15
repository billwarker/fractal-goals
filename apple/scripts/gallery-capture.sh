#!/bin/sh
# Captures the iPhone component gallery (FractalUI/Gallery) for apple/scripts/component-diff.mjs: builds
# the app (Debug) for the simulator, launches it with --gallery, and waits while it writes each specimen at
# 3× in light and dark, with its size in points. No UI test driving it, no server, no sign-in.
#
#   apple/scripts/gallery-capture.sh [output-dir]      (default apple/.build/gallery/native)
#
# Needs a built client/dist (the app bundles it) and the Xcode project generated
# (cd apple/App && ../Tools/.build/release/xcodegen generate). GALLERY_DEVICE picks the simulator.
set -eu
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="${1:-$ROOT/apple/.build/gallery/native}"
DEVICE="${GALLERY_DEVICE:-iPhone 17 Pro}"
DERIVED="$ROOT/apple/.build/gallery/derived"
BUNDLE_ID="$(grep -m1 'PRODUCT_BUNDLE_IDENTIFIER' "$ROOT/apple/App/project.yml" | sed 's/.*: *//')"

rm -rf "$OUT" && mkdir -p "$OUT"
xcrun simctl boot "$DEVICE" 2>/dev/null || true
cd "$ROOT/apple/App"
xcodebuild build -project FractalGoals.xcodeproj -scheme FractalGoals -configuration Debug \
  -destination "platform=iOS Simulator,name=$DEVICE" -derivedDataPath "$DERIVED" CODE_SIGNING_ALLOWED=NO -quiet
APP="$(find "$DERIVED/Build/Products/Debug-iphonesimulator" -maxdepth 1 -name '*.app' | head -1)"
# Booted and settled before the app goes on (a fresh CI runner may still be booting after the build).
xcrun simctl bootstatus "$DEVICE" -b >/dev/null
xcrun simctl install "$DEVICE" "$APP"
xcrun simctl terminate "$DEVICE" "$BUNDLE_ID" 2>/dev/null || true
SIMCTL_CHILD_GALLERY_DIR="$OUT" xcrun simctl launch "$DEVICE" "$BUNDLE_ID" --gallery >/dev/null

waited=0
until [ -f "$OUT/done" ]; do
  sleep 1
  waited=$((waited + 1))
  if [ "$waited" -ge 180 ]; then echo "The gallery capture didn't finish in 3 minutes" >&2; exit 1; fi
done
xcrun simctl terminate "$DEVICE" "$BUNDLE_ID" 2>/dev/null || true
echo "Captured $(ls "$OUT/light" | wc -l | tr -d ' ') specimens per theme to $OUT in ${waited}s"
