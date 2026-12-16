#!/bin/sh
# Runs the surface recipes (tests/fixtures/surface_recipes.json) in the app, light and dark, for
# client/scripts/surface-diff.mjs. Needs scripts/browser_test_server.py on 8012 with the showcase seed, a
# built client/dist, and the Xcode project generated. PARITY_BASE_URL names another test server (one started
# with BROWSER_SERVER_PORT), as client/scripts/surface-recipes.mjs takes it.
#
# By default the app runs them itself (apple/App/Sources/RecipeDriver.swift: through its own accessibility
# tree, a fraction of a second each). RECIPES_RUNNER=xcuitest runs them through SurfaceRecipeTests instead,
# tapping as a finger would: slower, and the check that real taps reach the same surfaces.
#
#   apple/scripts/surface-capture.sh [output-dir]     (default apple/.build/recipes/native)
#   RECIPES_ONLY=id,id apple/scripts/surface-capture.sh
#   RECIPES_THEMES=light apple/scripts/surface-capture.sh
#   RECIPES_RUNNER=xcuitest apple/scripts/surface-capture.sh
#   RECIPES_DUMP=1 apple/scripts/surface-capture.sh   (each page's elements, <theme>/<id>.before.txt)
#   RECIPES_FILE=draft.json apple/scripts/surface-capture.sh   (try recipes before adding them)
set -eu
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="${1:-$ROOT/apple/.build/recipes/native}"
DEVICE="${PARITY_DEVICE:-${GALLERY_DEVICE:-iPhone 17 Pro}}"
DERIVED="${RECIPES_DERIVED:-$ROOT/apple/.build/gallery/derived}"
mkdir -p "$DERIVED"
DERIVED="$(cd "$DERIVED" && pwd)"
RUNNER="${RECIPES_RUNNER:-app}"
mkdir -p "$OUT"
OUT="$(cd "$OUT" && pwd)"
UDID="$(xcrun simctl list devices available | grep -m1 "^[[:space:]]*$DEVICE (" | sed -n 's/.*(\([0-9A-F-]*\)).*/\1/p')"
DEST="platform=iOS Simulator,name=$DEVICE"
[ -n "$UDID" ] && DEST="id=$UDID"
xcrun simctl boot "${UDID:-$DEVICE}" 2>/dev/null || true
cd "$ROOT/apple/App"

# Built already, and nothing it is made from has changed since: skip the build.
built_since() {
  [ -f "$1" ] && [ -z "$(find "$ROOT/apple/App/Sources" "$ROOT/apple/App/UITests" "$ROOT/apple/App/project.yml" \
    "$ROOT/apple/FractalKit/Sources" "$ROOT/client/dist" -newer "$1" -type f -print -quit)" ]
}

if [ "$RUNNER" = xcuitest ]; then
  STAMP="$DERIVED/.built-for-testing"
  if built_since "$STAMP"; then
    echo "Build unchanged; skipping build-for-testing"
  else
    xcodebuild build-for-testing -project FractalGoals.xcodeproj -scheme FractalGoals \
      -destination "$DEST" -derivedDataPath "$DERIVED" \
      CODE_SIGNING_ALLOWED=NO COMPILER_INDEX_STORE_ENABLE=NO -quiet
    touch "$STAMP"
  fi
  # One app launch for every recipe, in both themes (SurfaceRecipeTests opens each page through the app).
  TEST_RUNNER_PARITY_BASE_URL="${PARITY_BASE_URL:-http://127.0.0.1:8012}" TEST_RUNNER_RECIPES_DIR="$OUT" TEST_RUNNER_RECIPES_THEMES="${RECIPES_THEMES:-light,dark}" TEST_RUNNER_RECIPES_ONLY="${RECIPES_ONLY:-}" \
    xcodebuild test-without-building -project FractalGoals.xcodeproj -scheme FractalGoals \
    -destination "$DEST" -derivedDataPath "$DERIVED" \
    -only-testing:FractalGoalsUITests/SurfaceRecipeTests CODE_SIGNING_ALLOWED=NO -quiet
  echo "Recipes captured to $OUT"
  exit 0
fi

STAMP="$DERIVED/.built-app"
if built_since "$STAMP"; then
  echo "Build unchanged; skipping the build"
else
  xcodebuild build -project FractalGoals.xcodeproj -scheme FractalGoals -configuration Debug \
    -destination "$DEST" -derivedDataPath "$DERIVED" \
    CODE_SIGNING_ALLOWED=NO COMPILER_INDEX_STORE_ENABLE=NO -quiet
  touch "$STAMP"
fi
# Booted and settled before the app goes on: on a fresh CI runner the boot above can still be under way, or
# have stopped, by the time a long build ends.
xcrun simctl bootstatus "${UDID:-$DEVICE}" -b >/dev/null
APP="$(find "$DERIVED/Build/Products/Debug-iphonesimulator" -maxdepth 1 -name '*.app' | head -1)"
BUNDLE_ID="$(grep -m1 'PRODUCT_BUNDLE_IDENTIFIER' "$ROOT/apple/App/project.yml" | sed 's/.*: *//')"
SERVER="${PARITY_BASE_URL:-http://127.0.0.1:8012}"
# Every seed's showcase account has the same id, so the app would keep the last server's data as its own:
# start from nothing when this simulator last ran against another server.
LAST="$DERIVED/.recipes-server-$(echo "$DEVICE" | tr ' ' '-')"
if [ "$(cat "$LAST" 2>/dev/null)" != "$SERVER" ]; then
  xcrun simctl uninstall "$DEVICE" "$BUNDLE_ID" 2>/dev/null || true
  echo "$SERVER" > "$LAST"
fi
xcrun simctl install "$DEVICE" "$APP"
xcrun simctl terminate "$DEVICE" "$BUNDLE_ID" 2>/dev/null || true
rm -f "$OUT/done" "$OUT/error.txt"
SIMCTL_CHILD_FRACTAL_API_URL="$SERVER" SIMCTL_CHILD_RECIPES_DIR="$OUT" \
SIMCTL_CHILD_RECIPES_FILE="${RECIPES_FILE:-$ROOT/tests/fixtures/surface_recipes.json}" \
SIMCTL_CHILD_RECIPES_THEMES="${RECIPES_THEMES:-light,dark}" SIMCTL_CHILD_RECIPES_ONLY="${RECIPES_ONLY:-}" SIMCTL_CHILD_RECIPES_DUMP="${RECIPES_DUMP:-}" \
  xcrun simctl launch "$DEVICE" "$BUNDLE_ID" --ui-testing --recipes >/dev/null
waited=0
until [ -f "$OUT/done" ]; do
  sleep 1
  waited=$((waited + 1))
  if [ "$waited" -ge 600 ]; then
    # What the app was showing when it stuck, for the artifact.
    xcrun simctl io "${UDID:-$DEVICE}" screenshot "$OUT/stuck.png" >/dev/null 2>&1 || true
    echo "The recipes didn't finish in 10 minutes (the screen then: $OUT/stuck.png)" >&2; exit 1
  fi
done
xcrun simctl terminate "$DEVICE" "$BUNDLE_ID" 2>/dev/null || true
if [ -f "$OUT/error.txt" ]; then echo "The recipe driver stopped: $(cat "$OUT/error.txt")" >&2; exit 1; fi
echo "Recipes captured to $OUT in ${waited}s"
