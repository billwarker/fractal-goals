#!/usr/bin/env bash
# Build Fractal Goals for the iOS Simulator and run it on a simulator of its own ("Fractal Review", an iPhone 17
# Pro), for trying a change on the Mac and comparing it with mobile web. Signed ad hoc, so the Keychain keeps
# you signed in (an unsigned build can't: error -34018). The recipe captures use their own simulator, so the
# two don't get in each other's way.
#
# Usage:
#   apple/scripts/sim-install.sh [server-url]          build, install and launch (default http://127.0.0.1:8001)
#   apple/scripts/sim-install.sh --shot [file]         save what the simulator shows now (default ~/Desktop)
#
# The simulator shows in Simulator, or in DeviceHub on Xcode versions that have no Simulator app.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
APP_DIR="$ROOT/apple/App"
DERIVED="$ROOT/apple/.build/sim-review"
BUNDLE_ID="${BUNDLE_ID:-com.fractalgoals.ios}"
SIM_NAME="${SIM_NAME:-Fractal Review}"
SIM_TYPE="${SIM_TYPE:-iPhone 17 Pro}"

# The review simulator's id, made the first time.
sim_id() {
    local id
    id="$(xcrun simctl list devices available -j | python3 -c '
import json, sys
name = sys.argv[1]
for runtime, devices in json.load(sys.stdin)["devices"].items():
    for device in devices:
        if device["name"] == name:
            print(device["udid"]); sys.exit()
' "$SIM_NAME")"
    if [ -z "$id" ]; then
        id="$(xcrun simctl create "$SIM_NAME" "$SIM_TYPE")"
    fi
    echo "$id"
}

if [ "${1:-}" = "--shot" ]; then
    FILE="${2:-$HOME/Desktop/fractal-sim-$(date +%Y%m%d-%H%M%S).png}"
    xcrun simctl io "$(sim_id)" screenshot "$FILE" >/dev/null
    echo "$FILE"
    exit 0
fi

SERVER_URL="${1:-http://127.0.0.1:8001}"

if [ ! -f "$ROOT/client/dist/index.html" ]; then
    echo "error: client/dist/index.html is missing. Run 'cd client && npm run build' first." >&2
    exit 1
fi

SIM_ID="$(sim_id)"
echo "Simulator:  $SIM_NAME ($SIM_ID)"
echo "Server URL: $SERVER_URL"
xcrun simctl boot "$SIM_ID" 2>/dev/null || true
# Shown in Simulator where Xcode has it, or in DeviceHub (newer Xcode shows simulators there).
XCODE_APPS="$(xcode-select -p)/../Applications"
for viewer in "$(xcode-select -p)/Applications/Simulator.app" "$XCODE_APPS/Simulator.app" "$XCODE_APPS/DeviceHub.app"; do
    if [ -d "$viewer" ]; then open -a "$viewer" || true; break; fi
done

echo "Building Debug app..."
(
    cd "$APP_DIR"
    xcodebuild \
        -project FractalGoals.xcodeproj \
        -scheme FractalGoals \
        -configuration Debug \
        -destination "id=$SIM_ID" \
        -derivedDataPath "$DERIVED" \
        CODE_SIGN_IDENTITY=- \
        CODE_SIGN_STYLE=Manual \
        DEVELOPMENT_TEAM= \
        PRODUCT_BUNDLE_IDENTIFIER="$BUNDLE_ID" \
        FRACTAL_API_URL="$SERVER_URL" \
        build -quiet
)

APP_PATH="$DERIVED/Build/Products/Debug-iphonesimulator/FractalGoals.app"
xcrun simctl terminate "$SIM_ID" "$BUNDLE_ID" 2>/dev/null || true
xcrun simctl install "$SIM_ID" "$APP_PATH"
# Straight after an install the old copy can still be shutting down ("outstanding termination assertions").
for attempt in 1 2 3 4 5; do
    if xcrun simctl launch "$SIM_ID" "$BUNDLE_ID" >/dev/null 2>&1; then break; fi
    [ "$attempt" = 5 ] && { echo "error: the app wouldn't launch on $SIM_NAME" >&2; exit 1; }
    sleep 2
done
echo "Running on $SIM_NAME. Screenshot: apple/scripts/sim-install.sh --shot"
