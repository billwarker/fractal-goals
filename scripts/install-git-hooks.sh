#!/bin/bash
# Installs small hooks that run the checked-out branch's own .githooks, so they never go stale. Git keeps
# one hooks folder for a repository and all its worktrees, so this covers every worktree.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HOOKS_DIR="$(cd "$ROOT_DIR" && cd "$(git rev-parse --git-common-dir)" && pwd)/hooks"
mkdir -p "$HOOKS_DIR"

for hook in pre-commit pre-push; do
    cat > "$HOOKS_DIR/$hook" <<'HOOK'
#!/bin/bash
# Installed by scripts/install-git-hooks.sh.
hook="$(git rev-parse --show-toplevel)/.githooks/$(basename "$0")"
[ -x "$hook" ] || exit 0
exec "$hook" "$@"
HOOK
    chmod +x "$HOOKS_DIR/$hook"
done

echo "Installed git hooks to $HOOKS_DIR"
