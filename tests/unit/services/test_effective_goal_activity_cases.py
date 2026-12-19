"""The server resolver is the reference for tests/fixtures/effective_goal_activities_cases.json, which the
client (utils/effectiveGoalActivities.js) and the iPhone (GoalActivityLinks) are checked against too."""
import json
from pathlib import Path
from types import SimpleNamespace

import pytest

from services.effective_goal_activities import resolve_effective_goals_by_activity

CASES = json.loads((Path(__file__).resolve().parents[3] / 'tests/fixtures/effective_goal_activities_cases.json').read_text())['cases']


def build(case):
    activities = {
        row['id']: SimpleNamespace(id=row['id'], name=row['id'], description=None, group_id=row['group_id'],
                                   deleted_at=row.get('deleted_at'))
        for row in case['activities']
    }
    groups = {
        row['id']: SimpleNamespace(id=row['id'], name=row['id'], parent_id=row['parent_id'], deleted_at=row.get('deleted_at'),
                                   children=[], activities=[])
        for row in case['groups']
    }
    for group in groups.values():
        if group.parent_id in groups:
            groups[group.parent_id].children.append(group)
    for activity in activities.values():
        if activity.group_id in groups:
            groups[activity.group_id].activities.append(activity)
    goals = {
        row['id']: SimpleNamespace(
            id=row['id'], name=row['id'], parent_id=row['parent_id'], deleted_at=None,
            inherit_parent_activities=row['inherit_parent_activities'], children=[],
            associated_activities=[activities[a] for a in row['associated_activity_ids'] if a in activities],
            associated_activity_groups=[groups[g] for g in row['associated_activity_group_ids'] if g in groups],
        )
        for row in case['goals']
    }
    for goal in goals.values():
        if goal.parent_id in goals:
            goals[goal.parent_id].children.append(goal)
    return goals


@pytest.mark.unit
@pytest.mark.parametrize('case', CASES, ids=[case['name'] for case in CASES])
def test_resolver_matches_shared_case(case):
    goals = build(case)
    resolved = resolve_effective_goals_by_activity(goals, list(case['expected']))
    assert {activity: sorted(goal.id for goal in found) for activity, found in resolved.items()} == case['expected']
