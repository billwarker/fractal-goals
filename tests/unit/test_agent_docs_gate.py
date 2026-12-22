from pathlib import Path

import pytest

from scripts.check_agent_docs import MAX_BYTES, MAX_LINES, verify


@pytest.fixture
def docs_root(tmp_path):
    (tmp_path / "docs" / "domains").mkdir(parents=True)
    for name in (*MAX_BYTES, *MAX_LINES, "docs/README.md"):
        path = tmp_path / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text("ok\n")
    return tmp_path


def test_repository_agent_docs_are_within_limits():
    verify(Path(__file__).resolve().parents[2])


def test_files_exactly_at_their_limits_pass(docs_root):
    (docs_root / "index.md").write_bytes(b"x" * MAX_BYTES["index.md"])
    (docs_root / "AGENTS.md").write_text("x\n" * MAX_LINES["AGENTS.md"])
    verify(docs_root)


@pytest.mark.parametrize(
    ("name", "content"),
    [
        ("index.md", "x" * (MAX_BYTES["index.md"] + 1)),
        ("AGENTS.md", "x\n" * (MAX_LINES["AGENTS.md"] + 1)),
        ("client/CLAUDE.md", "x\n" * (MAX_LINES["client/CLAUDE.md"] + 1)),
    ],
)
def test_one_over_a_limit_fails(docs_root, name, content):
    (docs_root / name).write_text(content)
    with pytest.raises(SystemExit, match=name):
        verify(docs_root)


def test_broken_link_fails_and_external_or_anchor_links_do_not(docs_root):
    page = docs_root / "docs" / "domains" / "goals.md"
    page.write_text("[a](https://example.com) [b](#here) [c](../../index.md#top)\n")
    verify(docs_root)
    page.write_text("[gone](missing.md)\n")
    with pytest.raises(SystemExit, match="missing.md"):
        verify(docs_root)
