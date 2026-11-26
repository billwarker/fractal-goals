#!/bin/bash
# Regenerates apple/FractalKit/Sources/FractalAPI from docs/api/openapi.json.
# `--check` fails instead of writing when the committed code is out of date (CI runs it).
set -euo pipefail

APPLE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ROOT_DIR="$(cd "$APPLE_DIR/.." && pwd)"
OUT_DIR="$APPLE_DIR/FractalKit/Sources/FractalAPI/Generated"
WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT

swift build --package-path "$APPLE_DIR/Tools" -c release --product swift-openapi-generator >/dev/null
python3 "$APPLE_DIR/scripts/swift_spec.py" "$ROOT_DIR/docs/api/openapi.json" "$WORK_DIR/openapi.json"
"$APPLE_DIR/Tools/.build/release/swift-openapi-generator" generate "$WORK_DIR/openapi.json" \
    --config "$APPLE_DIR/FractalKit/openapi-generator-config.yaml" \
    --output-directory "$WORK_DIR/out" >/dev/null 2>"$WORK_DIR/log" || { cat "$WORK_DIR/log"; exit 1; }
if grep -q "warning" "$WORK_DIR/log"; then
    echo "The generator skipped part of the spec:" >&2
    grep "warning" "$WORK_DIR/log" >&2
    exit 1
fi

if [[ "${1:-}" == "--check" ]]; then
    diff -r "$WORK_DIR/out" "$OUT_DIR" >/dev/null || {
        echo "apple/FractalKit/Sources/FractalAPI/Generated is out of date: run apple/scripts/generate-api.sh" >&2
        exit 1
    }
    exit 0
fi
rm -rf "$OUT_DIR"
mkdir -p "$OUT_DIR"
cp "$WORK_DIR/out/"*.swift "$OUT_DIR/"
