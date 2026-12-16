#!/bin/sh
# One surface recipe on both platforms, for the edit-and-look loop: runs it on mobile web and in the app
# (one theme, the build skipped when nothing changed), diffs it, and prints where the screenshots are.
#
#   apple/scripts/surface-peek.sh <recipe-id> [light|dark]
#   PARITY_DEVICE="iPhone 16e" apple/scripts/surface-peek.sh programs.options
set -eu
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
ID="${1:?a recipe id from tests/fixtures/surface_recipes.json}"
THEME="${2:-light}"
cd "$ROOT/client"
node scripts/surface-recipes.mjs --only "$ID" >/dev/null
RECIPES_ONLY="$ID" RECIPES_THEMES="$THEME" "$ROOT/apple/scripts/surface-capture.sh" >/dev/null
node scripts/surface-diff.mjs --only "$ID" | grep -v '^ *✗.*(\(light\|dark\)): not captured' || true
echo "web:    $ROOT/apple/.build/recipes/web/$THEME/$ID.screen.png"
echo "iPhone: $ROOT/apple/.build/recipes/native/$THEME/$ID.screen.png"
