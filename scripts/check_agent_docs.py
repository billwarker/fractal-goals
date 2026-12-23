#!/usr/bin/env python3
"""Keep what every agent reads first short, and its links working.

Remove this gate if agents stop loading these files at the start of each session.
"""

from __future__ import annotations

from pathlib import Path
import re

MAX_BYTES = {"index.md": 12 * 1024}
MAX_LINES = {
    "AGENTS.md": 150,
    "client/CLAUDE.md": 30,
    "services/CLAUDE.md": 30,
    "apple/CLAUDE.md": 30,
    "tests/CLAUDE.md": 30,
}
LINK = re.compile(r"\]\(([^)\s]+)\)")


def _broken_links(root: Path, path: Path) -> list[str]:
    broken = []
    for target in LINK.findall(path.read_text(encoding="utf-8")):
        if re.match(r"[a-z]+:|#", target):
            continue
        if not (path.parent / target.split("#")[0]).exists():
            broken.append(f"{path.relative_to(root).as_posix()}: broken link {target}")
    return broken


def verify(root: Path) -> None:
    failures = []
    for name, limit in MAX_BYTES.items():
        size = len((root / name).read_bytes())
        if size > limit:
            failures.append(
                f"{name}: {size} bytes exceeds {limit}; move detail to its docs/domains/ page"
            )
    for name, limit in MAX_LINES.items():
        lines = len((root / name).read_text(encoding="utf-8").splitlines())
        if lines > limit:
            failures.append(f"{name}: {lines} lines exceeds {limit}; shorten it or move detail to docs/domains/")
    documents = [root / name for name in (*MAX_BYTES, *MAX_LINES, "docs/README.md")]
    documents += sorted((root / "docs" / "domains").glob("*.md"))
    for path in documents:
        failures += _broken_links(root, path)
    if failures:
        raise SystemExit("Agent docs gate failed:\n- " + "\n- ".join(failures))


if __name__ == "__main__":
    verify(Path(__file__).resolve().parents[1])
    print("Agent docs are short and their links resolve")
