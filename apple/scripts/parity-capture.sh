#!/bin/sh
# Captures the practice screens on mobile web and in the iPhone app, on the same seeded data, for
# side-by-side comparison. Needs scripts/browser_test_server.py running (port 8012), a built
# client/dist, and the Xcode project generated (cd apple/App && ../Tools/.build/release/xcodegen generate).
#
#   apple/scripts/parity-capture.sh [output-dir]
#
# Both sides draw at 390×844 points: the web as the visual sweep's "phone" viewport, the app on an
# iPhone 16e simulator, in light appearance.
set -eu
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="${1:-$ROOT/apple/.build/parity}"
DEVICE="${PARITY_DEVICE:-iPhone 16e}"
mkdir -p "$OUT"

(cd "$ROOT/client" && node "$ROOT/apple/scripts/parity-web.mjs" "$OUT" goals sessions notes)

xcrun simctl boot "$DEVICE" 2>/dev/null || true
xcrun simctl ui "$DEVICE" appearance light
cd "$ROOT/apple/App"
TEST_RUNNER_PARITY_DIR="$OUT" xcodebuild test -project FractalGoals.xcodeproj -scheme FractalGoals \
  -destination "platform=iOS Simulator,name=$DEVICE" -only-testing:FractalGoalsUITests/ParityCaptureTests \
  CODE_SIGNING_ALLOWED=NO -quiet
echo "Captured to $OUT"
