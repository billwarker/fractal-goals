"""GET /api/<root>/goals/time-stats: activity time per goal for the FlowTree's time split and edge details
(planning/inheritance-and-flowtree-time-2026-12.md, Phase 3)."""
from datetime import datetime, timedelta, timezone
from uuid import uuid4

import pytest

from models import (
    ActivityDefinition, ActivityInstance, CircuitRun, CircuitRunSlot, Goal, Session, activity_goal_associations,
)


def _goal(db_session, root, parent, name):
    goal = Goal(id=str(uuid4()), name=name, owner_id=root.owner_id, root_id=root.id, parent_id=parent.id,
                level_id=parent.level_id, created_at=datetime.now(timezone.utc) - timedelta(days=60))
    db_session.add(goal)
    db_session.flush()
    return goal


def _activity(db_session, root, name, *goals):
    activity = ActivityDefinition(id=str(uuid4()), root_id=root.id, name=name)
    db_session.add(activity)
    db_session.flush()
    for goal in goals:
        db_session.execute(activity_goal_associations.insert().values(activity_id=activity.id, goal_id=goal.id))
    return activity


def _instance(db_session, root, session, activity, *, days_ago, seconds):
    stop = datetime.now(timezone.utc) - timedelta(days=days_ago)
    instance = ActivityInstance(id=str(uuid4()), root_id=root.id, session_id=session.id, activity_definition_id=activity.id,
                                completed=True, duration_seconds=seconds, created_at=stop - timedelta(seconds=seconds),
                                time_start=stop - timedelta(seconds=seconds), time_stop=stop)
    db_session.add(instance)
    db_session.flush()
    return instance


@pytest.fixture
def practice(db_session, sample_ultimate_goal):
    root = sample_ultimate_goal
    root.created_at = datetime.now(timezone.utc) - timedelta(days=90)
    front_lever = _goal(db_session, root, root, 'Front Lever')
    hspu = _goal(db_session, root, root, 'HSPU')
    tuck = _goal(db_session, root, front_lever, 'Tuck holds')
    session = Session(id=str(uuid4()), root_id=root.id, owner_id=root.owner_id, name='Upper body',
                      session_start=datetime.now(timezone.utc) - timedelta(days=40), completed=True)
    db_session.add(session)
    db_session.flush()
    holds = _activity(db_session, root, 'Tuck hold', tuck)
    pike = _activity(db_session, root, 'Pike push ups', hspu)
    shared = _activity(db_session, root, 'Hollow body', front_lever, hspu)
    recent_hold = _instance(db_session, root, session, holds, days_ago=1, seconds=600)
    _instance(db_session, root, session, holds, days_ago=40, seconds=900)
    _instance(db_session, root, session, pike, days_ago=2, seconds=300)
    _instance(db_session, root, session, shared, days_ago=3, seconds=120)
    db_session.commit()
    return root, front_lever, hspu, tuck, session, recent_hold


def _stats(client, root, **params):
    response = client.get(f'/api/{root.id}/goals/time-stats', query_string=params)
    assert response.status_code == 200, response.get_json()
    return response.get_json()


@pytest.mark.integration
def test_time_rolls_up_and_shared_instances_count_in_full_for_each_sibling(authed_client, practice):
    root, front_lever, hspu, tuck, _, recent_hold = practice
    goals = _stats(authed_client, root)['goals']
    assert goals[tuck.id]['seconds'] == 1500
    # Front Lever: its child's 1500 plus the shared 120; HSPU: 300 plus the same 120, counted in full.
    assert goals[front_lever.id]['seconds'] == 1620
    assert goals[hspu.id]['seconds'] == 420
    # The root counts each instance once.
    assert goals[root.id]['seconds'] == 1920
    assert goals[root.id]['instance_count'] == 4
    assert goals[tuck.id]['last_activity_at'][:19] == recent_hold.time_stop.strftime('%Y-%m-%dT%H:%M:%S')


@pytest.mark.integration
def test_window_limits_time_but_not_last_activity(authed_client, practice):
    root, front_lever, _, tuck, _, _ = practice
    windowed = _stats(authed_client, root, days=30)
    assert windowed['window_days'] == 30 and windowed['cutoff']
    assert windowed['goals'][tuck.id]['seconds'] == 600
    assert windowed['goals'][tuck.id]['instance_count'] == 1
    assert windowed['goals'][front_lever.id]['seconds'] == 720
    assert _stats(authed_client, root, days='all')['window_days'] is None


@pytest.mark.integration
def test_last_activity_matches_the_goal_timeline(authed_client, practice):
    root, front_lever, hspu, tuck, _, _ = practice
    goals = _stats(authed_client, root)['goals']
    for goal in (root, front_lever, hspu, tuck):
        timeline = authed_client.get(f'/api/{root.id}/goals/{goal.id}/activity-heatmap', query_string={
            'view': 'entries', 'metric': 'activities', 'include_children': 'true',
        }).get_json()
        newest = max(entry['timestamp'] for entry in timeline['entries'])
        assert goals[goal.id]['last_activity_at'][:19] == newest[:19], goal.name


@pytest.mark.integration
def test_circuit_members_share_their_run_time(authed_client, db_session, practice):
    """Members have no time of their own: a 600 s run gives each of its two members 300 s, and the root
    counts the run once."""
    root, front_lever, hspu, tuck, session, _ = practice
    before = _stats(authed_client, root)['goals']
    now = datetime.now(timezone.utc) - timedelta(hours=2)
    run = CircuitRun(id=str(uuid4()), root_id=root.id, session_id=session.id, name='Superset', status='completed',
                     time_start=now, time_stop=now + timedelta(minutes=10), duration_seconds=600,
                     completed_at=now + timedelta(minutes=10))
    db_session.add(run)
    db_session.flush()
    for order, activity in enumerate((_activity(db_session, root, 'Circuit tuck', tuck), _activity(db_session, root, 'Circuit pike', hspu))):
        instance = ActivityInstance(id=str(uuid4()), root_id=root.id, session_id=session.id,
                                    activity_definition_id=activity.id, completed=True, created_at=now)
        db_session.add(instance)
        db_session.flush()
        db_session.add(CircuitRunSlot(id=str(uuid4()), circuit_run_id=run.id, activity_definition_id=activity.id,
                                      activity_instance_id=instance.id, sort_order=order, activity_name=activity.name,
                                      has_sets=False, has_metrics=False))
    db_session.commit()

    after = _stats(authed_client, root)['goals']
    assert after[tuck.id]['seconds'] - before[tuck.id]['seconds'] == 300
    assert after[front_lever.id]['seconds'] - before[front_lever.id]['seconds'] == 300
    assert after[hspu.id]['seconds'] - before[hspu.id]['seconds'] == 300
    assert after[root.id]['seconds'] - before[root.id]['seconds'] == 600


@pytest.mark.integration
def test_query_count_does_not_grow_with_the_tree(authed_client, db_session, practice, query_counter):
    root, *_ = practice
    query_counter['total'] = 0
    _stats(authed_client, root)
    small = query_counter['total']
    for index in range(15):
        parent = _goal(db_session, root, root, f'Extra {index}')
        child = _goal(db_session, root, parent, f'Extra child {index}')
        _activity(db_session, root, f'Extra activity {index}', child)
    db_session.commit()
    query_counter['total'] = 0
    _stats(authed_client, root)
    assert query_counter['total'] == small


@pytest.mark.integration
def test_an_unknown_fractal_is_not_found(authed_client):
    assert authed_client.get(f'/api/{uuid4()}/goals/time-stats').status_code == 404
