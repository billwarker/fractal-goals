#!/usr/bin/env bash
# Build and install Fractal Goals on a connected physical iPhone: an optimised Release build (as people will
# run it), or Debug with --debug
# (planning/iphone-parity-phase-2-2026-11-30.md W5).
#
# Signing prerequisites (one-time setup):
#   1. Sign in to Xcode -> Settings -> Accounts with your Apple ID (free Personal Team works
#      for 7-day Debug installs; a paid Apple Developer Team avoids weekly re-signing).
#   2. Export your 10-character Team ID:
#        export DEVELOPMENT_TEAM="YOURTEAMID"
#      (Find it in Xcode -> Signing & Capabilities, or via `security find-identity -v -p codesigning`.)
#   3. On the iPhone:
#        - Enable Settings -> Privacy & Security -> Developer Mode (requires reboot).
#        - Connect via USB (or pair on the same Wi-Fi) and tap "Trust This Computer".
#        - After the first install, trust your developer certificate in
#          Settings -> General -> VPN & Device Management.
#   4. Build client/dist first (`cd client && npm run build`) so the embedded web bundle exists.
#   5. If pointing at a local Mac server, bind it to 0.0.0.0 and pass your Mac's LAN IP
#      (e.g. http://192.168.1.42:8001), not 127.0.0.1.
#
# Usage:
#   DEVELOPMENT_TEAM=ABCDE12345 apple/scripts/device-install.sh [server-url] [--device <id-or-name>] [--no-launch] [--debug]
#   (default server-url: https://my.fractalgoals.com)
#
# Examples:
#   DEVELOPMENT_TEAM=ABCDE12345 apple/scripts/device-install.sh
#   DEVELOPMENT_TEAM=ABCDE12345 apple/scripts/device-install.sh http://192.168.1.42:8001
#   DEVELOPMENT_TEAM=ABCDE12345 apple/scripts/device-install.sh https://staging.fractalgoals.com --device "Will's iPhone"
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
APP_DIR="$ROOT/apple/App"
DERIVED="$ROOT/apple/.build/device/derived"
BUNDLE_ID="${BUNDLE_ID:-com.fractalgoals.ios}"

usage() {
    sed -n '2,29p' "$0" | sed 's/^# \{0,1\}//'
    exit 1
}

if [ $# -ge 1 ] && [[ "$1" != -* ]]; then
    SERVER_URL="$1"
    shift
else
    SERVER_URL="https://my.fractalgoals.com"
fi

DEVICE_ARG=""
LAUNCH=1
CONFIGURATION=Release
while [ $# -gt 0 ]; do
    case "$1" in
        --device)
            DEVICE_ARG="${2:?--device requires a device UDID, identifier, or name}"
            shift 2
            ;;
        --no-launch)
            LAUNCH=0
            shift
            ;;
        --debug)
            CONFIGURATION=Debug
            shift
            ;;
        -h|--help)
            usage
            ;;
        *)
            echo "Unknown argument: $1" >&2
            usage
            ;;
    esac
done

if [ -z "${DEVELOPMENT_TEAM:-}" ]; then
    echo "error: DEVELOPMENT_TEAM is not set. Export your Apple Team ID (e.g. DEVELOPMENT_TEAM=ABCDE12345)." >&2
    exit 1
fi

if [ ! -f "$ROOT/client/dist/index.html" ]; then
    echo "error: client/dist/index.html is missing. Run 'cd client && npm run build' first." >&2
    exit 1
fi

if [ ! -d "$APP_DIR/FractalGoals.xcodeproj" ]; then
    echo "error: $APP_DIR/FractalGoals.xcodeproj not found. Generate it with xcodegen first." >&2
    exit 1
fi

# Discover a connected physical iPhone via devicectl JSON output.
DEVICES_JSON="$(mktemp)"
trap 'rm -f "$DEVICES_JSON"' EXIT
xcrun devicectl list devices --json-output "$DEVICES_JSON" >/dev/null

DEVICE_INFO="$(python3 - "$DEVICES_JSON" "$DEVICE_ARG" <<'PY'
import json, sys

data = json.load(open(sys.argv[1]))
wanted = sys.argv[2].strip().lower()
devices = data.get("result", {}).get("devices", [])

candidates = []
for d in devices:
    hw = d.get("hardwareProperties", {})
    props = d.get("deviceProperties", {})
    conn = d.get("connectionProperties", {})
    if hw.get("platform") != "iOS":
        continue
    # From Xcode 27, devicectl leaves "reality" off physical devices and marks only simulators ("simulated").
    reality = hw.get("reality") or d.get("properties", {}).get("hardware", {}).get("reality")
    if reality == "simulated":
        continue
    name = props.get("name", "")
    udid = hw.get("udid", "")
    ident = d.get("identifier", "")
    state = conn.get("tunnelState", "")
    candidates.append((ident, udid, name, state))

if wanted:
    matches = [c for c in candidates if wanted in (c[0].lower(), c[1].lower(), c[2].lower())]
else:
    matches = candidates

if not matches:
    sys.stderr.write("error: no matching connected physical iPhone found.\n")
    if candidates:
        sys.stderr.write("Connected iOS devices:\n")
        for ident, udid, name, state in candidates:
            sys.stderr.write(f"  - {name} (udid={udid}, id={ident}, state={state})\n")
    sys.exit(1)

ident, udid, name, _ = matches[0]
print(f"{ident}\t{udid}\t{name}")
PY
)"

IFS=$'\t' read -r DEVICE_ID DEVICE_UDID DEVICE_NAME <<<"$DEVICE_INFO"
echo "Target device: $DEVICE_NAME (UDID: $DEVICE_UDID)"
echo "Server URL:    $SERVER_URL"

echo "Building $CONFIGURATION app..."
(
    cd "$APP_DIR"
    xcodebuild \
        -project FractalGoals.xcodeproj \
        -scheme FractalGoals \
        -configuration "$CONFIGURATION" \
        -destination "id=$DEVICE_UDID" \
        -derivedDataPath "$DERIVED" \
        CODE_SIGN_STYLE=Automatic \
        DEVELOPMENT_TEAM="$DEVELOPMENT_TEAM" \
        PRODUCT_BUNDLE_IDENTIFIER="$BUNDLE_ID" \
        FRACTAL_API_URL="$SERVER_URL" \
        -allowProvisioningUpdates \
        build
)

APP_PATH="$DERIVED/Build/Products/$CONFIGURATION-iphoneos/FractalGoals.app"
if [ ! -d "$APP_PATH" ]; then
    echo "error: built app not found at $APP_PATH" >&2
    exit 1
fi

echo "Installing on $DEVICE_NAME..."
xcrun devicectl device install app --device "$DEVICE_ID" "$APP_PATH"

if [ "$LAUNCH" -eq 1 ]; then
    echo "Launching $BUNDLE_ID..."
    xcrun devicectl device process launch --device "$DEVICE_ID" "$BUNDLE_ID"
fi

echo "Done."
