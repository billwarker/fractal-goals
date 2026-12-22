"""One create request saves the goal, its condition, activities, groups and sequence together, or nothing."""
from concurrent.futures import ThreadPoolExecutor
from threading import Barrier
import uuid

import pytest

from models import (
    ActivityDefinition, ActivityGroup, Goal, GoalLevel, GoalSequenceTrack, activity_goal_associations,
    goal_activity_group_associations,
)
from tests.integration.test_goal_conditions_api import _create_goal, _threshold

pytestmark = pytest.mark.integration


def _activity(db_session, root, name, group=None):
    row = ActivityDefinition(id=str(uuid.uuid4()), root_id=root.id, name=name, group_id=group.id if group else None)
    db_session.add(row)
    db_session.commit()
    return row


def _group(db_session, root, name='Group'):
    row = ActivityGroup(id=str(uuid.uuid4()), root_id=root.id, name=name)
    db_session.add(row)
    db_session.commit()
    return row


def _payload(parent_id, **fields):
    return {'id': str(uuid.uuid4()), 'name': 'New', 'type': 'ShortTermGoal', 'parent_id': parent_id, **fields}


def _links(db_session, goal_id):
    db_session.expire_all()
    activities = activity_goal_associations
    groups = goal_activity_group_associations
    return (
        set(db_session.execute(activities.select().with_only_columns(activities.c.activity_id).where(
            activities.c.goal_id == goal_id, activities.c.deleted_at.is_(None))).scalars()),
        set(db_session.execute(groups.select().with_only_columns(groups.c.activity_group_id).where(
            groups.c.goal_id == goal_id, groups.c.deleted_at.is_(None))).scalars()),
    )


def test_everything_is_saved_by_the_one_request(
    authed_client, db_session, sample_ultimate_goal, sample_activity_definition,
):
    root = sample_ultimate_goal
    other, group = _activity(db_session, root, 'Other'), _group(db_session, root)
    sibling = _create_goal(authed_client, root.id, root.id, name='Now')['id']
    body = _payload(
        root.id, completion_condition='activity_threshold', condition=_threshold(sample_activity_definition),
        activity_ids=[other.id], group_ids=[group.id],
    )
    body['sequence'] = {'goal_ids': [sibling, body['id']]}

    response = authed_client.post(f'/api/{root.id}/goals', json=body)

    assert response.status_code == 201, response.get_json()
    # The threshold's own activity stays linked though the list left it out.
    assert _links(db_session, body['id']) == ({other.id, sample_activity_definition.id}, {group.id})
    created, first = db_session.get(Goal, body['id']), db_session.get(Goal, sibling)
    assert (first.sequence_position, first.paused) == (1, False)
    assert (created.sequence_position, created.paused) == (2, True)
    assert created.sequence_track_id == first.sequence_track_id


def test_a_threshold_activity_covered_by_a_linked_group_is_not_linked_twice(
    authed_client, db_session, sample_ultimate_goal, sample_activity_definition,
):
    group = _group(db_session, sample_ultimate_goal)
    sample_activity_definition.group_id = group.id
    db_session.commit()
    body = _payload(sample_ultimate_goal.id, completion_condition='activity_threshold',
                    condition=_threshold(sample_activity_definition), group_ids=[group.id])
    assert authed_client.post(f'/api/{sample_ultimate_goal.id}/goals', json=body).status_code == 201
    assert _links(db_session, body['id']) == (set(), {group.id})


@pytest.mark.parametrize('broken, field, code', [
    ({'activity_ids': ['gone']}, 'activity_ids', 'association_not_found'),
    ({'group_ids': ['gone']}, 'group_ids', 'association_not_found'),
    ({'completion_condition': 'activity_threshold', 'condition': {}}, 'condition', None),
    ({'sequence': {'goal_ids': ['gone', 'SELF']}}, 'sequence', 'sequence_invalid'),
    ({'sequence': {'goal_ids': ['gone', 'also gone']}}, 'sequence', 'sequence_invalid'),
    ({'sequence': {'track_id': 'gone', 'goal_ids': ['gone', 'SELF']}}, 'sequence', 'sequence_invalid'),
])
def test_nothing_is_left_when_any_part_is_refused(
    broken, field, code, authed_client, db_session, sample_ultimate_goal, sample_activity_definition,
):
    root = sample_ultimate_goal
    group = _group(db_session, root)
    body = {**_payload(root.id, activity_ids=[sample_activity_definition.id], group_ids=[group.id]), **broken}
    if 'sequence' in body:
        body['sequence']['goal_ids'] = [body['id'] if item == 'SELF' else item for item in body['sequence']['goal_ids']]
    version = root.row_version

    response = authed_client.post(f'/api/{root.id}/goals', json=body)

    assert response.status_code == 400
    assert response.get_json()['field'] == field
    if code:
        assert response.get_json()['code'] == code
    assert _links(db_session, body['id']) == (set(), set())
    assert db_session.get(Goal, body['id']) is None
    assert db_session.query(GoalSequenceTrack).count() == 0
    assert db_session.get(Goal, root.id).row_version == version
    # The same id still works once the problem is fixed.
    fixed = _payload(root.id, id=body['id'])
    assert authed_client.post(f'/api/{root.id}/goals', json=fixed).status_code == 201


def test_joining_a_sequence_keeps_a_step_added_since(authed_client, db_session, sample_ultimate_goal):
    root = sample_ultimate_goal.id
    one, two, added = (_create_goal(authed_client, root, root, name=name)['id'] for name in ('1', '2', 'added'))
    track = authed_client.post(f'/api/{root}/sequence-tracks', json={
        'parent_goal_id': root, 'goal_ids': [one, two, added]}).get_json()
    body = _payload(root)
    body['sequence'] = {'track_id': track['id'], 'goal_ids': [one, two, body['id']]}
    assert authed_client.post(f'/api/{root}/goals', json=body).status_code == 201
    steps = authed_client.get(f"/api/{root}/goals/{one}/sequence").get_json()['steps']
    assert [step['id'] for step in steps] == [one, two, added, body['id']]


def test_a_sibling_on_a_customised_level_can_share_the_sequence(authed_client, db_session, sample_ultimate_goal, test_user):
    root = sample_ultimate_goal.id
    sibling = _create_goal(authed_client, root, root)['id']
    custom = GoalLevel(id=str(uuid.uuid4()), name='Short Term Goal', rank=3, owner_id=test_user.id, root_id=root)
    db_session.add(custom)
    db_session.flush()
    db_session.get(Goal, sibling).level_id = custom.id
    db_session.commit()
    body = _payload(root)
    body['sequence'] = {'goal_ids': [sibling, body['id']]}
    response = authed_client.post(f'/api/{root}/goals', json=body)
    assert response.status_code == 201, response.get_json()


def test_the_same_create_twice_makes_one_goal(authed_client, db_session, sample_ultimate_goal):
    root = sample_ultimate_goal.id
    body = _payload(root)
    assert authed_client.post(f'/api/{root}/goals', json=body).status_code == 201
    again = authed_client.post(f'/api/{root}/goals', json=body)
    assert again.status_code == 409
    assert (again.get_json()['code'], again.get_json()['already_created']) == ('client_id_taken', True)


def test_simultaneous_creates_under_one_parent(app, authed_client, db_session, sample_ultimate_goal, sample_activity_definition):
    """Two sends of one create make one goal; two different creates, linked and plain, both land."""
    root, activity_id = sample_ultimate_goal.id, sample_activity_definition.id

    def send_all(bodies):
        barrier = Barrier(len(bodies))

        def send(body):
            client = app.test_client()
            barrier.wait()
            return client.post(f'/api/{root}/goals', json=body, headers=authed_client.headers)
        with ThreadPoolExecutor(len(bodies)) as pool:
            return list(pool.map(send, bodies))

    same = _payload(root, activity_ids=[activity_id])
    results = send_all([same, same])
    assert sorted(result.status_code for result in results) == [201, 409], [r.get_json() for r in results]
    assert next(r for r in results if r.status_code == 409).get_json()['already_created'] is True
    for _ in range(3):
        results = send_all([
            _payload(root, activity_ids=[activity_id]), _payload(root), _payload(root, activity_ids=[activity_id]),
        ])
        assert [result.status_code for result in results] == [201, 201, 201], [r.get_json() for r in results]


def test_a_level_without_children_cannot_complete_through_them(authed_client, db_session, sample_ultimate_goal):
    root = sample_ultimate_goal.id
    parent = _create_goal(authed_client, root, root, completion_condition='children')['id']
    response = authed_client.post(f'/api/{root}/goals', json=_payload(
        parent, type='ImmediateGoal', completion_condition='children'))
    assert (response.status_code, response.get_json()['field']) == (400, 'condition')

    leaf = _create_goal(authed_client, root, parent, type='ImmediateGoal')['id']
    assert authed_client.put(f'/api/{root}/goals/{leaf}', json={'completion_condition': 'children'}).status_code == 400

    lonely = _create_goal(authed_client, root, root, completion_condition='children')['id']
    immediate = db_session.get(Goal, leaf).level_id
    converted = authed_client.patch(f'/api/{root}/goals/{lonely}/convert-level', json={'level_id': immediate})
    assert converted.status_code == 400
    assert 'Change how it completes first' in converted.get_json()['error']


def test_level_rules_name_their_field(authed_client, db_session, sample_ultimate_goal):
    root = sample_ultimate_goal.id
    level = db_session.get(Goal, _create_goal(authed_client, root, root)['id']).level
    level.description_required = True
    db_session.commit()
    refused = authed_client.post(f'/api/{root}/goals', json=_payload(root)).get_json()
    assert (refused['field'], refused['code']) == ('description', 'description_required')
    parent = _create_goal(authed_client, root, root, type='LongTermGoal')['id']
    db_session.get(Goal, parent).level.max_children = 0
    db_session.commit()
    refused = authed_client.post(f'/api/{root}/goals', json=_payload(parent, description='Why')).get_json()
    assert (refused['field'], refused['code']) == ('parent_id', 'parent_full')


def test_the_threshold_activity_cannot_be_unlinked_from_its_goal(
    authed_client, db_session, sample_ultimate_goal, sample_activity_definition,
):
    root = sample_ultimate_goal
    other = _activity(db_session, root, 'Other')
    goal = _create_goal(authed_client, root.id, root.id, _threshold(sample_activity_definition))['id']
    url = f'/api/{root.id}/goals/{goal}/associations/batch'
    refused = authed_client.put(url, json={'activity_ids': [other.id], 'group_ids': []})
    assert (refused.status_code, refused.get_json()['code']) == (409, 'condition_activity_required')
    assert sample_activity_definition.name in refused.get_json()['error']
    assert _links(db_session, goal)[0] == {sample_activity_definition.id}

    # Counted some other way, the direct link may go.
    group = _group(db_session, root)
    sample_activity_definition.group_id = group.id
    db_session.commit()
    assert authed_client.put(url, json={'activity_ids': [other.id], 'group_ids': [group.id]}).status_code == 200
    assert _links(db_session, goal) == ({other.id}, {group.id})
