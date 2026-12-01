#!/bin/sh
# Runs the surface recipes (tests/fixtures/surface_recipes.json) in the app, light then dark, for
# client/scripts/surface-diff.mjs. Needs scripts/browser_test_server.py on 8012 with the showcase seed, a
# built client/dist, and the Xcode project generated.
#
#   apple/scripts/surface-capture.sh [output-dir]     (default apple/.build/recipes/native)
#   RECIPES_ONLY=id,id apple/scripts/surface-capture.sh
set -eu
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="${1:-$ROOT/apple/.build/recipes/native}"
DEVICE="${PARITY_DEVICE:-${GALLERY_DEVICE:-iPhone 17 Pro}}"
DERIVED="$ROOT/apple/.build/gallery/derived"
mkdir -p "$OUT"
OUT="$(cd "$OUT" && pwd)"
xcrun simctl boot "$DEVICE" 2>/dev/null || true
cd "$ROOT/apple/App"
xcodebuild build-for-testing -project FractalGoals.xcodeproj -scheme FractalGoals \
  -destination "platform=iOS Simulator,name=$DEVICE" -derivedDataPath "$DERIVED" CODE_SIGNING_ALLOWED=NO -quiet
for theme in light dark; do
  TEST_RUNNER_RECIPES_DIR="$OUT" TEST_RUNNER_RECIPES_THEME="$theme" TEST_RUNNER_RECIPES_ONLY="${RECIPES_ONLY:-}" \
    xcodebuild test-without-building -project FractalGoals.xcodeproj -scheme FractalGoals \
    -destination "platform=iOS Simulator,name=$DEVICE" -derivedDataPath "$DERIVED" \
    -only-testing:FractalGoalsUITests/SurfaceRecipeTests CODE_SIGNING_ALLOWED=NO -quiet
done
echo "Recipes captured to $OUT"
