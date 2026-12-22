"""One inheritance rule (planning/inheritance-and-flowtree-time-2026-12.md, Phase 2): a goal linked to a group
reaches activities in its live subgroups on every read, as the Goals list does."""
from datetime import datetime, timedelta, timezone
from uuid import uuid4

import pytest

from models import ActivityDefinition, ActivityGroup, ActivityInstance, Session
from services.goal_activity_scope_sql import group_lineage_ids, group_subtree_ids, load_group_parents
from services.goal_condition_evidence import associated_goal_ids
from services.metrics import GoalMetricsService


@pytest.fixture
def subgroup_practice(db_session, sample_goal_hierarchy):
    root = sample_goal_hierarchy['ultimate']
    goal = sample_goal_hierarchy['short_term']
    now = datetime.now(timezone.utc) - timedelta(days=1)
    for row in sample_goal_hierarchy.values():
        row.created_at = now - timedelta(days=2)
    push = ActivityGroup(id=str(uuid4()), root_id=root.id, name='Push')
    horizontal = ActivityGroup(id=str(uuid4()), root_id=root.id, name='Horizontal', parent_id=push.id)
    db_session.add_all([push, horizontal])
    db_session.flush()
    activity = ActivityDefinition(id=str(uuid4()), root_id=root.id, name='Pike Push Ups', group_id=horizontal.id)
    session = Session(id=str(uuid4()), root_id=root.id, owner_id=root.owner_id, name='Push day',
                      session_start=now, completed=True, total_duration_seconds=300)
    db_session.add_all([activity, session])
    db_session.flush()
    instance = ActivityInstance(id=str(uuid4()), root_id=root.id, session_id=session.id, activity_definition_id=activity.id,
                                completed=True, duration_seconds=300, created_at=now, time_start=now,
                                time_stop=now + timedelta(minutes=5))
    db_session.add(instance)
    db_session.commit()
    return root, goal, push, horizontal, activity, instance


@pytest.mark.integration
def test_a_parent_group_link_reaches_subgroup_activities_on_every_read(authed_client, db_session, subgroup_practice):
    root, goal, push, _, activity, instance = subgroup_practice
    assert authed_client.post(f'/api/{root.id}/goals/{goal.id}/activity-groups/{push.id}').status_code in (200, 201)

    listed = authed_client.get(f'/api/{root.id}/goals/{goal.id}/activities').get_json()
    assert activity.id in {item['id'] for item in listed}

    timeline = authed_client.get(f'/api/{root.id}/goals/{goal.id}/activity-heatmap',
                                 query_string={'view': 'entries', 'metric': 'activities'}).get_json()
    assert [entry['entity_id'] for entry in timeline['entries']] == [instance.id]

    metrics = GoalMetricsService(db_session).get_metrics_for_goal(goal.id)['recursive']
    assert metrics['activities_count'] == 1
    assert metrics['activities_duration_seconds'] == 300

    assert associated_goal_ids(db_session, activity.id, [goal.id]) == {goal.id}


@pytest.mark.integration
def test_group_reach_walks_only_through_live_groups(db_session, subgroup_practice):
    root, _, push, horizontal, _, _ = subgroup_practice
    leaf = ActivityGroup(id=str(uuid4()), root_id=root.id, name='Paralettes', parent_id=horizontal.id)
    db_session.add(leaf)
    db_session.commit()
    parents = load_group_parents(db_session, root.id)
    assert group_lineage_ids(parents, leaf.id) == {leaf.id, horizontal.id, push.id}
    assert group_subtree_ids(parents, {push.id}) == {push.id, horizontal.id, leaf.id}

    horizontal.deleted_at = datetime.now(timezone.utc)
    db_session.commit()
    parents = load_group_parents(db_session, root.id)
    # The resolver stops at a deleted group, so a link on Push no longer reaches Paralettes.
    assert group_lineage_ids(parents, leaf.id) == {leaf.id}
    assert group_subtree_ids(parents, {push.id}) == {push.id}
