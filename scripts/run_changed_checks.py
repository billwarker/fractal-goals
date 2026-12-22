#!/usr/bin/env python3
"""Run the checks this branch's changes can affect, several at a time.

Compares the working tree (commits, edits and new files) with where the branch left origin/main. The backend tests
are a selection; CI still runs every suite in full. Uses only the standard library.
"""

from __future__ import annotations

import argparse
import ast
from collections.abc import Iterable
from concurrent.futures import ThreadPoolExecutor, as_completed
from dataclasses import dataclass
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
PYTHON = "fractal-goals-venv/bin/python"
SYNC = "./run-tests.sh sync-generated"
BACKEND_DIRS = ("services", "blueprints", "models", "validators", "contracts")
BACKEND_FILES = {"app.py", "config.py", "extensions.py", "request_identity.py", "account_tiers.py"}
# Changing one of these can break any endpoint, so the tests that walk the whole API or schema run too.
SHARED = re.compile(r"^(models/|migrations/|validators/__init__|contracts/|tests/conftest\.py$|tests/test_env\.py$)")
WHOLE_API_TESTS = (
    "tests/integration/test_api_contract.py",
    "tests/integration/test_cross_account_access.py",
    "tests/integration/test_demo_snapshots.py",
    "tests/integration/test_sync_feed_api.py",
)
PYTEST_SHARDS = 3
MAX_PARALLEL = 4
FAILURE_LINES = 60


@dataclass(frozen=True)
class Check:
    name: str
    command: tuple[str, ...]
    cwd: str = "."
    fix: str = ""


def _is_backend(path: str) -> bool:
    return path in BACKEND_FILES or (path.endswith(".py") and path.split("/")[0] in BACKEND_DIRS)


def _module(path: str) -> str:
    return path.removesuffix(".py").removesuffix("/__init__").replace("/", ".")


def _imports(source: str, module: str, is_package: bool) -> set[str]:
    found: set[str] = set()
    package = module if is_package else module.rpartition(".")[0]
    for node in ast.walk(ast.parse(source)):
        if isinstance(node, ast.Import):
            found.update(alias.name for alias in node.names)
        elif isinstance(node, ast.ImportFrom):
            base = node.module or ""
            if node.level:
                parts = package.split(".")
                base = ".".join([*parts[: len(parts) - node.level + 1], *([base] if base else [])])
            found.add(base)
            found.update(f"{base}.{alias.name}" for alias in node.names)
    return found


def select_tests(changed: Iterable[str], sources: dict[str, str]) -> list[str]:
    """The backend test files for these changes. `sources` maps every backend and test path to its text."""
    changed = set(changed)
    tests = {path for path in sources if re.search(r"(^|/)test_[^/]*\.py$", path) and path.startswith("tests/")}
    selected = {path for path in changed if path in tests}
    if any(SHARED.search(path) for path in changed):
        selected.update(path for path in WHOLE_API_TESTS if path in tests)

    code = {path: text for path, text in sources.items() if _is_backend(path)}
    imports = {path: _imports(text, _module(path), path.endswith("/__init__.py")) for path, text in code.items()}
    modules = {path for path in changed if _is_backend(path) and not path.endswith("/__init__.py")}
    # Blueprints that use a changed module, directly or through one other module, are covered by the tests
    # named after them; packages re-export too much to follow.
    affected = set(modules)
    for _ in range(2):
        names = {_module(path) for path in affected}
        affected |= {path for path, used in imports.items() if used & names and not path.endswith("/__init__.py")}
    blueprints = {Path(path).stem for path in affected if path.startswith("blueprints/")}

    stems = {Path(path).stem for path in changed if path.endswith(".py") and not path.startswith("tests/")} - {"__init__"}
    fixtures = {Path(path).name for path in changed if path.startswith("tests/fixtures/")}
    words = stems | fixtures
    mentions = re.compile("|".join(rf"\b{re.escape(word)}\b" for word in sorted(words))) if words else None
    for path in tests:
        name = Path(path).stem.removeprefix("test_")
        if name in blueprints or (mentions and mentions.search(sources[path])):
            selected.add(path)
    return sorted(selected)


def shard(paths: list[str], sizes: dict[str, int], count: int) -> list[list[str]]:
    """Split test files into at most `count` groups of about equal size."""
    groups: list[list[str]] = [[] for _ in range(min(count, len(paths)))]
    totals = [0] * len(groups)
    for path in sorted(paths, key=lambda item: (-sizes.get(item, 0), item)):
        smallest = totals.index(min(totals))
        groups[smallest].append(path)
        totals[smallest] += sizes.get(path, 0)
    return groups


def plan(changed: Iterable[str], sources: dict[str, str], existing: set[str], has_swift: bool, base: str) -> list[Check]:
    changed = sorted(set(changed))
    present = [path for path in changed if path in existing]

    def touches(*prefixes: str) -> bool:
        return any(path.startswith(prefixes) for path in changed)

    # Slowest first, so they don't end up waiting for a free slot.
    checks: list[Check] = []
    if touches("apple/FractalKit/", "tests/fixtures/") and has_swift:
        checks.append(Check("swift tests", ("swift", "test", "--package-path", "apple/FractalKit")))
    if touches("docs/api/openapi.json", "apple/FractalKit/Sources/FractalAPI/", "apple/scripts/swift_spec.py") and has_swift:
        checks.append(Check("swift api types", ("apple/scripts/generate-api.sh", "--check"), fix=SYNC))

    selected = select_tests(changed, sources)
    groups = shard(selected, {path: len(text) for path, text in sources.items()}, PYTEST_SHARDS)
    for number, group in enumerate(groups, 1):
        checks.append(Check(
            f"backend tests {number}/{len(groups)} ({len(group)} files)",
            (PYTHON, "scripts/run_isolated_backend_tests.py", "-o", "addopts=--strict-markers", "-q", *group),
            fix="./run-tests.sh file <path>",
        ))
    if touches("agent_adapter/"):
        checks.append(Check("agent adapter tests", ("./run-tests.sh", "agent-adapter")))

    scripts = [path.removeprefix("client/") for path in present
               if path.startswith("client/") and path.endswith((".js", ".jsx", ".mjs"))]
    modules = [path for path in scripts if path.startswith("src/")]
    if modules:
        checks.append(Check("client tests", ("npm", "run", "-s", "test:related", "--", *modules, "--reporter=dot"), "client"))
    if scripts:
        checks.append(Check("eslint", ("npx", "eslint", "--max-warnings=0", "--no-warn-ignored", *scripts), "client",
                            "npm run lint:fix in client/"))
    if any(_is_backend(path) for path in changed) or touches("requirements.txt", "pyrightconfig.json", ".basedpyright/"):
        checks.append(Check("python types", ("fractal-goals-venv/bin/basedpyright",)))
        checks.append(Check("backend size limits", (PYTHON, "scripts/check_backend_maintainability.py")))
    if touches("client/"):
        for name, script in (("client types", "typecheck"), ("client size limits", "check:maintainability"),
                             ("unused client modules", "check:unused"),
                             ("responsive audit", "check:responsive"), ("theme contrast", "check:contrast"),
                             ("web style budget", "check:web-styles")):
            checks.append(Check(name, ("npm", "run", "-s", script), "client"))
    if touches("client/", "apple/", "tests/fixtures/", "docs/api/", "blueprints/"):
        checks += [
            Check("shared fixtures", ("npm", "run", "-s", "check:fixtures"), "client", SYNC),
            Check("design tokens", ("npm", "run", "-s", "check:tokens"), "client", SYNC),
            Check("web css sizes", ("node", "apple/scripts/generate-web-css.mjs", "--check"), fix=SYNC),
            Check("iphone components", ("node", "apple/scripts/check-components.mjs", "--strict", "--since", base),
                  fix=f"{SYNC}; if the iPhone must follow later, add an entry to apple/parity-pending.json"),
            Check("iphone api coverage", ("node", "apple/scripts/check-api-coverage.mjs")),
            Check("iphone parity list", ("node", "apple/scripts/check-parity.mjs")),
            Check("iphone hand-set sizes", ("node", "apple/scripts/check-native-literals.mjs")),
            Check("iphone reuse", ("node", "apple/scripts/check-native-reuse.mjs")),
        ]
    if touches("services/agent_", "validators/", "agent_adapter/"):
        checks.append(Check("agent proposal schema", (PYTHON, "scripts/generate_agent_proposal_schema.py", "--check"), fix=SYNC))
    shell = [path for path in present if path.endswith(".sh") or path.startswith(".githooks/")]
    if shell:
        checks.append(Check("shell syntax", ("bash", "-c", 'for f in "$@"; do bash -n "$f" || exit 1; done', "_", *shell)))
    if changed:
        checks.append(Check("agent docs", (PYTHON, "scripts/check_agent_docs.py")))
    return checks


def without_git_context(environment: dict[str, str]) -> dict[str, str]:
    """Git points GIT_DIR and friends at this repository while a hook runs. Tools that keep their own clones
    (Swift's package manager, tests that create repositories) would then act on this one."""
    kept = {"GIT_SSH", "GIT_SSH_COMMAND", "GIT_ASKPASS"}
    return {name: value for name, value in environment.items() if not name.startswith("GIT_") or name in kept}


def _git(*args: str) -> str:
    return subprocess.run(["git", *args], cwd=ROOT, check=True, capture_output=True, text=True,
                          env=without_git_context(dict(os.environ))).stdout


def _paths(output: str) -> set[str]:
    return {path for path in output.split("\0") if path}


def _run(check: Check, log: Path) -> tuple[int, float]:
    environment = dict(without_git_context(dict(os.environ)), ENV="testing")
    environment.setdefault("PERF_TIME_BUDGET_SCALE", "2")
    started = time.monotonic()
    with log.open("w") as output:
        try:
            code = subprocess.run(check.command, cwd=ROOT / check.cwd, stdout=output, stderr=subprocess.STDOUT,
                                  stdin=subprocess.DEVNULL, env=environment).returncode
        except OSError as error:
            output.write(f"Could not start {check.command[0]}: {error}\n")
            code = 127
    return code, time.monotonic() - started


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--base", default="origin/main", help="the branch this work will merge into")
    parser.add_argument("--list", action="store_true", help="print the checks without running them")
    options = parser.parse_args()

    try:
        fork = _git("merge-base", "HEAD", options.base).strip()
    except subprocess.CalledProcessError:
        print(f"Can't find where this branch left {options.base}. Run git fetch origin main.", file=sys.stderr)
        return 2
    files = _paths(_git("ls-files", "-z", "--cached", "--others", "--exclude-standard"))
    existing = {path for path in files if (ROOT / path).is_file()}
    changed = _paths(_git("diff", "-z", "--name-only", "--no-renames", fork))
    changed |= _paths(_git("ls-files", "-z", "--others", "--exclude-standard"))
    sources = {path: (ROOT / path).read_text(encoding="utf-8") for path in existing
               if _is_backend(path) or (path.startswith("tests/") and path.endswith(".py"))}
    checks = plan(changed, sources, existing, shutil.which("swift") is not None, options.base)
    if not checks:
        print(f"Nothing differs from {options.base}.")
        return 0

    print(f"{len(changed)} files differ from {options.base}; {len(checks)} checks.")
    if options.list:
        for check in checks:
            print(f"  {check.name}")
        return 0
    if not (ROOT / PYTHON).exists() or not (ROOT / "client/node_modules").exists():
        print("This worktree isn't set up: run scripts/setup-worktree.sh", file=sys.stderr)
        return 2

    logs = Path(tempfile.mkdtemp(prefix="fractal-changed-"))
    failures = []
    started = time.monotonic()
    with ThreadPoolExecutor(MAX_PARALLEL) as pool:
        running = {}
        for number, check in enumerate(checks):
            log = logs / f"{number:02d}-{re.sub(r'[^a-z0-9]+', '-', check.name.lower()).strip('-')}.log"
            running[pool.submit(_run, check, log)] = (check, log)
        for future in as_completed(running):
            check, log = running[future]
            code, seconds = future.result()
            print(f"  {'✓' if code == 0 else '✗'} {check.name} ({seconds:.0f}s)", flush=True)
            if code:
                failures.append((check, log))

    for check, log in failures:
        lines = log.read_text(errors="replace").splitlines()
        print(f"\n✗ {check.name}: {' '.join(check.command)[:200]}")
        print("\n".join(lines[-FAILURE_LINES:]))
        if check.fix:
            print(f"Fix: {check.fix}")
        print(f"Full log: {log}")
    if failures:
        print(f"\n{len(failures)} of {len(checks)} checks failed: {', '.join(check.name for check, _ in failures)}")
        return 1
    shutil.rmtree(logs)
    print(f"All {len(checks)} checks passed in {time.monotonic() - started:.0f}s. "
          "CI also runs the full suites, the browser tests and the iPhone app's UI tests.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
