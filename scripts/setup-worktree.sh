#!/bin/bash
# Makes this checkout or worktree ready to run every check. Safe to run again: it only does what's missing.
#
#   scripts/setup-worktree.sh           # set up
#   scripts/setup-worktree.sh --check   # change nothing; print what's missing (Claude's SessionStart hook)
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MAIN_DIR="$(cd "$(cd "$ROOT_DIR" && git rev-parse --git-common-dir)/.." && pwd)"
VENV="$ROOT_DIR/fractal-goals-venv"
REQUIREMENTS=(requirements.txt requirements-test.txt agent_adapter/requirements.txt)
CHECK=0
[ "${1:-}" = "--check" ] && CHECK=1

# Another checkout's venv is only right for this one while both ask for the same packages.
same_requirements() {
    local file
    for file in "${REQUIREMENTS[@]}"; do
        cmp -s "$ROOT_DIR/$file" "$MAIN_DIR/$file" || return 1
    done
}

venv_state() {
    if [ ! -x "$VENV/bin/python" ]; then
        echo missing
    elif [ -L "$VENV" ] && ! same_requirements; then
        echo outdated
    else
        echo ok
    fi
}

# npm records what it installed in node_modules/.package-lock.json; compare it with the lockfile.
client_state() {
    [ -f "$ROOT_DIR/client/node_modules/.package-lock.json" ] || { echo missing; return; }
    (cd "$ROOT_DIR/client" && node -e '
        const read = (file) => JSON.parse(require("fs").readFileSync(file, "utf8")).packages;
        const installed = read("node_modules/.package-lock.json");
        const behind = Object.entries(read("package-lock.json")).some(([name, wanted]) => name
            && (installed[name] ? installed[name].version !== wanted.version : !wanted.optional));
        console.log(behind ? "outdated" : "ok");
    ') 2>/dev/null || echo missing
}

database_state() {
    [ -x "$VENV/bin/python" ] || { echo unknown; return; }
    (cd "$ROOT_DIR" && "$VENV/bin/python" - <<'PY'
from dotenv import dotenv_values
import psycopg2
try:
    psycopg2.connect(dotenv_values(".env.testing")["DATABASE_URL"], connect_timeout=2).close()
    print("ok")
except psycopg2.OperationalError:
    print("unreachable")
PY
    ) 2>/dev/null || echo unknown
}

if [ "$CHECK" = 1 ]; then
    problems=()
    [ "$(venv_state)" = ok ] || problems+=("Python environment is $(venv_state)")
    [ "$(client_state)" = ok ] || problems+=("client packages are $(client_state)")
    [ "$(database_state)" = unreachable ] && problems+=("test database is unreachable (./run-tests.sh db-up)")
    if [ ${#problems[@]} -gt 0 ]; then
        echo "This worktree isn't ready to run the checks. Run scripts/setup-worktree.sh."
        printf -- '- %s\n' "${problems[@]}"
    fi
    exit 0
fi

case "$(venv_state)" in
    ok) echo "✓ Python environment" ;;
    *)
        # Only ever remove a link this script made, never a real environment.
        [ -L "$VENV" ] && rm "$VENV"
        if [ -e "$VENV" ]; then
            echo "✗ $VENV exists but has no working Python. Look at it, move it away, then run this again." >&2
            exit 1
        elif [ "$MAIN_DIR" != "$ROOT_DIR" ] && [ -x "$MAIN_DIR/fractal-goals-venv/bin/python" ] && same_requirements; then
            ln -s "$MAIN_DIR/fractal-goals-venv" "$VENV"
            echo "✓ Python environment (shared with $MAIN_DIR)"
        else
            echo "Creating a Python environment…"
            python3 -m venv "$VENV"
            for file in "${REQUIREMENTS[@]}"; do
                "$VENV/bin/python" -m pip install -q -r "$ROOT_DIR/$file"
            done
            echo "✓ Python environment (its own)"
        fi
        ;;
esac

if [ "$(client_state)" = ok ]; then
    echo "✓ Client packages"
else
    (cd "$ROOT_DIR/client" && npm ci --no-audit --no-fund --loglevel=error)
    echo "✓ Client packages (installed)"
fi

if [ "$(database_state)" = ok ]; then
    echo "✓ Test database"
else
    echo "✗ Test database isn't reachable: run ./run-tests.sh db-up"
    exit 1
fi
echo "Ready. Before finishing a change, run ./run-tests.sh changed"
