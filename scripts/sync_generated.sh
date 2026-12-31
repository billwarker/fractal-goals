#!/bin/bash
# Regenerates every generated file, in dependency order. Run through ./run-tests.sh sync-generated.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PYTHON="$ROOT_DIR/fractal-goals-venv/bin/python"
export ENV=testing
step() { printf '\n→ %s\n' "$1"; }

cd "$ROOT_DIR"
step "API contract (docs/api/openapi.json)"
"$PYTHON" scripts/generate_openapi.py | tail -1
step "Agent proposal schema"
"$PYTHON" scripts/generate_agent_proposal_schema.py

if command -v swift >/dev/null 2>&1; then
    step "Swift API types (the first run in a worktree builds the generator, a few minutes)"
    apple/scripts/generate-api.sh
else
    step "Swift API types: skipped, no Swift here. If the API contract changed, run this on a Mac."
fi

cd "$ROOT_DIR/client"
step "Design tokens and goal icons"
npm run -s export:tokens
step "Shared test fixtures"
npm run -s export:fixtures
step "Component specs and the component catalogue (needs Chromium: npx playwright install chromium)"
npm run -s parity:specs
step "Web CSS sizes used by the iPhone"
node ../apple/scripts/generate-web-css.mjs

cd "$ROOT_DIR"
step "Files that differ from the last commit"
git status --short
