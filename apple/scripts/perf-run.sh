#!/bin/sh
# The speed tests (apple/App/UITests/PerformanceTests.swift) on a production-sized account, in a Release build,
# on a simulator of their own, then their report against apple/performance-budget.json.
# Needs the large seed on its own server:
#   BROWSER_SERVER_PORT=8014 BROWSER_SERVER_SEED=large python3 scripts/browser_test_server.py   (from client/)
#
#   apple/scripts/perf-run.sh [--baseline]      PERF_BASE_URL (default http://127.0.0.1:8014), PERF_DEVICE
#   PERF_ONLY=testGoalsTreeGesturesOnALargeFractal apple/scripts/perf-run.sh --baseline   (one test)
#   FRACTAL_EDGE_GLOW=halo apple/scripts/perf-run.sh --baseline   (the goal tree's halo glow instead of the blur)
set -e
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
BASE="${PERF_BASE_URL:-http://127.0.0.1:8014}"
DEVICE="${PERF_DEVICE:-Fractal Perf iPhone 17 Pro}"
DERIVED="$ROOT/apple/.build/derived-perf"
OUT="$ROOT/apple/.build/perf"
LOG="$OUT/timings.jsonl"

curl -sf -o /dev/null "$BASE/" || { echo "No server at $BASE: start the large seed (see the top of this script)." >&2; exit 1; }
# A simulator of its own, so the parity runs' app data and this account's never meet.
if ! xcrun simctl list devices | grep -q "$DEVICE ("; then
  xcrun simctl create "$DEVICE" "iPhone 17 Pro" >/dev/null
fi
UDID=$(xcrun simctl list devices | grep "$DEVICE (" | head -1 | sed -E 's/.*\(([0-9A-F-]{36})\).*/\1/')
xcrun simctl boot "$UDID" 2>/dev/null || true
# Each run starts signed out with nothing on the phone, so the first download is measured too.
xcrun simctl uninstall "$UDID" com.fractalgoals.ios 2>/dev/null || true

mkdir -p "$OUT"
rm -f "$LOG"
cd "$ROOT/apple/App"
xcodebuild build-for-testing -project FractalGoals.xcodeproj -scheme FractalGoals -configuration Release \
  -destination "id=$UDID" -derivedDataPath "$DERIVED" CODE_SIGNING_ALLOWED=NO COMPILER_INDEX_STORE_ENABLE=NO -quiet
TEST_RUNNER_PARITY_BASE_URL="$BASE" TEST_RUNNER_FRACTAL_PERF_LOG="$LOG" TEST_RUNNER_FRACTAL_EDGE_GLOW="${FRACTAL_EDGE_GLOW:-}" \
  xcodebuild test-without-building -project FractalGoals.xcodeproj -scheme FractalGoals -configuration Release \
  -destination "id=$UDID" -derivedDataPath "$DERIVED" -only-testing:"FractalGoalsUITests/PerformanceTests${PERF_ONLY:+/$PERF_ONLY}" \
  CODE_SIGNING_ALLOWED=NO 2>&1 | grep -E "error:|Test Case.*(passed|failed)|TEST (SUCCEEDED|FAILED)" || true
node "$ROOT/apple/scripts/perf-report.mjs" "$LOG" "$@"
