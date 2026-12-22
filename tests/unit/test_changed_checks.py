import pytest

from scripts.run_changed_checks import SYNC, plan, select_tests, shard, without_git_context

SOURCES = {
    "services/__init__.py": "from services import timer_rules\n",
    "services/timer_rules.py": "",
    "services/timer_service.py": "from services.timer_rules import clamp\n",
    "services/_relative.py": "from .timer_rules import clamp\n",
    "blueprints/timers_api.py": "from services.timer_service import TimerService\n",
    "blueprints/notes_api.py": "import services.note_service\n",
    "models/common.py": "",
    "tests/conftest.py": "",
    "tests/unit/test_timer_math.py": "from services import timer_rules\n",
    "tests/unit/test_media.py": "load('media_types.json')\n",
    "tests/integration/test_timers_api.py": "client.post('/timers')\n",
    "tests/integration/test_notes_api.py": "client.get('/notes')\n",
    "tests/integration/test_api_contract.py": "",
    "tests/integration/test_sync_feed_api.py": "",
}


def names(changed, has_swift=False, existing=None):
    existing = set(changed) if existing is None else existing
    return {check.name for check in plan(changed, SOURCES, existing, has_swift, "origin/main")}


@pytest.mark.parametrize(
    ("changed", "expected"),
    [
        ([], []),
        (["client/src/main.jsx"], []),
        # Named in a test, and used by a blueprint through one other service.
        (["services/timer_rules.py"], ["tests/integration/test_timers_api.py", "tests/unit/test_timer_math.py"]),
        (["blueprints/notes_api.py"], ["tests/integration/test_notes_api.py"]),
        (["tests/unit/test_media.py"], ["tests/unit/test_media.py"]),
        (["tests/fixtures/media_types.json"], ["tests/unit/test_media.py"]),
        # Shared code runs the tests that walk the whole API and schema.
        (["models/common.py"], ["tests/integration/test_api_contract.py", "tests/integration/test_sync_feed_api.py"]),
        (["tests/conftest.py"], ["tests/integration/test_api_contract.py", "tests/integration/test_sync_feed_api.py"]),
        # A deleted module still selects the tests that name it.
        (["services/removed_thing.py"], []),
        (["tests/unit/test_deleted.py"], []),
    ],
)
def test_backend_test_selection(changed, expected):
    assert select_tests(changed, SOURCES) == expected


@pytest.mark.parametrize(("count", "groups"), [(0, 0), (1, 1), (2, 2), (3, 3), (4, 3)])
def test_shards_cover_every_file_once(count, groups):
    paths = [f"tests/test_{number}.py" for number in range(count)]
    result = shard(paths, {path: 10 for path in paths}, 3)
    assert len(result) == groups
    assert all(result)
    assert sorted(path for group in result for path in group) == paths


def test_shards_balance_by_size():
    assert shard(["a", "b", "c"], {"a": 100, "b": 60, "c": 50}, 2) == [["a"], ["b", "c"]]


def test_no_changes_need_no_checks():
    assert names([]) == set()


def test_documentation_only_needs_the_docs_gate():
    assert names(["planning/idea.md"]) == {"agent docs"}


def test_backend_change_runs_types_size_limits_and_its_tests():
    result = names(["services/timer_rules.py"])
    assert {"python types", "backend size limits"} <= result
    assert any(name.startswith("backend tests") for name in result)
    assert "eslint" not in result


def test_client_change_runs_lint_related_tests_and_the_iphone_gate():
    result = names(["client/src/main.jsx"])
    assert {"eslint", "client tests", "client types", "iphone components", "shared fixtures"} <= result
    assert "python types" not in result


def test_deleted_client_file_is_not_passed_to_lint_or_vitest():
    result = names(["client/src/gone.jsx"], existing=set())
    assert "eslint" not in result and "client tests" not in result
    assert "client types" in result


def test_swift_tests_need_swift():
    assert "swift tests" in names(["apple/FractalKit/Sources/A.swift"], has_swift=True)
    assert "swift tests" not in names(["apple/FractalKit/Sources/A.swift"], has_swift=False)


def test_generated_file_checks_name_the_one_command_that_fixes_them():
    checks = plan(["client/src/main.jsx", "validators/auth.py"], SOURCES, set(), False, "origin/main")
    generated = {"shared fixtures", "design tokens", "web css sizes", "iphone components", "agent proposal schema"}
    assert {check.name for check in checks if SYNC in check.fix} == generated


def test_checks_do_not_inherit_the_repository_a_git_hook_runs_in():
    hook = {"GIT_DIR": "/repo/.git", "GIT_INDEX_FILE": "index", "GIT_WORK_TREE": "/repo", "GIT_SSH_COMMAND": "ssh", "PATH": "/bin"}
    assert without_git_context(hook) == {"GIT_SSH_COMMAND": "ssh", "PATH": "/bin"}
