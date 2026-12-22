"""Deleting a goal: the root is refused, the preview says what goes, and undo brings back exactly that."""
from datetime import timedelta
import uuid

import pytest

from models import Goal, GoalDeletion, GoalLevel, Note, User
from tests.integration.test_goal_conditions_api import (
    _complete, _create_goal, _instance, _session, _threshold,
)
from tests.integration.test_sync_feed_api import _changes, _snapshot

pytestmark = pytest.mark.integration


def _delete(client, root, goal, query=''):
    response = client.delete(f'/api/{root}/goals/{goal}{query}')
    assert response.status_code == 200, response.get_json()
    return response.get_json()


def _restore(client, root, deletion_id):
    return client.post(f'/api/{root}/goal-deletions/{deletion_id}/restore')


def _state(db_session, ids):
    db_session.expire_all()
    return [(g.sequence_position, bool(g.paused)) for g in (db_session.get(Goal, i) for i in ids)]


def _track(client, root, ids):
    response = client.post(f'/api/{root}/sequence-tracks', json={'parent_goal_id': root, 'goal_ids': ids})
    assert response.status_code == 201
    return response.get_json()['id']


def _note(db_session, root, goal_id):
    note = Note(id=str(uuid.uuid4()), root_id=root, context_type='goal', context_id=goal_id, goal_id=goal_id, content='x')
    db_session.add(note)
    db_session.commit()
    return note.id


def test_the_root_goal_is_not_an_ordinary_delete(authed_client, db_session, sample_ultimate_goal):
    root = sample_ultimate_goal.id
    response = authed_client.delete(f'/api/{root}/goals/{root}')
    assert (response.status_code, response.get_json()['code']) == (409, 'root_goal_delete')
    assert authed_client.get(f'/api/{root}/goals/{root}/delete-preview').status_code == 409
    assert authed_client.get(f'/api/{root}/goals').status_code == 200


def test_preview_counts_everything_under_the_goal(authed_client, db_session, sample_ultimate_goal, sample_activity_definition):
    root = sample_ultimate_goal.id
    goal = _create_goal(authed_client, root, root, _threshold(sample_activity_definition), name='Now', type='LongTermGoal')['id']
    child = _create_goal(authed_client, root, goal, type='MidTermGoal')['id']
    grandchild = _create_goal(authed_client, root, child)['id']
    upcoming = _create_goal(authed_client, root, root, name='After', type='LongTermGoal')['id']
    _track(authed_client, root, [goal, upcoming])
    _note(db_session, root, goal)
    _note(db_session, root, grandchild)

    preview = authed_client.get(f'/api/{root}/goals/{goal}/delete-preview').get_json()
    assert preview == {
        'goal_id': goal, 'descendant_count': 2, 'note_count': 2,
        'activity_names': [sample_activity_definition.name], 'activity_group_names': [],
        'has_activity_threshold': True, 'sequence_position': 1, 'next_step': {'id': upcoming, 'name': 'After'},
    }
    assert authed_client.get(f'/api/{root}/goals/{upcoming}/delete-preview').get_json()['next_step'] is None


def test_undo_restores_exactly_what_the_delete_took(authed_client, db_session, sample_ultimate_goal):
    root = sample_ultimate_goal.id
    goal = _create_goal(authed_client, root, root, type='LongTermGoal')['id']
    child, earlier = (_create_goal(authed_client, root, goal)['id'] for _ in range(2))
    kept = _note(db_session, root, child)
    _delete(authed_client, root, earlier)
    parent_version = db_session.get(Goal, root).row_version

    deletion = _delete(authed_client, root, goal)
    assert deletion['deleted_goal_count'] == 2
    db_session.expire_all()
    assert db_session.get(Note, kept).deleted_at is not None
    assert db_session.get(Goal, root).row_version == parent_version + 1

    for _ in range(2):  # Undoing twice is harmless.
        response = _restore(authed_client, root, deletion['deletion_id'])
        assert (response.status_code, response.get_json()['restored_goal_count']) == (200, 2)
    db_session.expire_all()
    assert [db_session.get(Goal, i).deleted_at is None for i in (goal, child, earlier)] == [True, True, False]
    assert db_session.get(Note, kept).deleted_at is None


@pytest.mark.parametrize('deleted, count', [(0, 3), (1, 3), (2, 3), (0, 2), (1, 2)])
def test_undo_returns_the_goal_to_its_place_in_the_sequence(deleted, count, authed_client, db_session, sample_ultimate_goal):
    root = sample_ultimate_goal.id
    ids = [_create_goal(authed_client, root, root, name=str(i))['id'] for i in range(count)]
    _track(authed_client, root, ids)
    before = _state(db_session, ids)
    deletion = _delete(authed_client, root, ids[deleted])
    assert _restore(authed_client, root, deletion['deletion_id']).get_json()['sequence_restored'] is True
    assert _state(db_session, ids) == before


def test_a_sequence_changed_since_is_left_alone(authed_client, db_session, sample_ultimate_goal):
    root = sample_ultimate_goal.id
    ids = [_create_goal(authed_client, root, root, name=str(i))['id'] for i in range(3)]
    track = _track(authed_client, root, ids)
    deletion = _delete(authed_client, root, ids[0])
    authed_client.put(f'/api/{root}/sequence-tracks/{track}', json={'goal_ids': [ids[2], ids[1]]})
    response = _restore(authed_client, root, deletion['deletion_id'])
    assert (response.status_code, response.get_json()['sequence_restored']) == (200, False)
    assert _state(db_session, ids) == [(None, False), (2, True), (1, False)]


def test_undo_is_refused_when_it_cannot_be_whole(authed_client, db_session, sample_ultimate_goal):
    root = sample_ultimate_goal.id
    parent = _create_goal(authed_client, root, root, type='LongTermGoal')['id']
    child = _create_goal(authed_client, root, parent)['id']
    child_deletion = _delete(authed_client, root, child)['deletion_id']
    parent_deletion = _delete(authed_client, root, parent)['deletion_id']
    assert _restore(authed_client, root, child_deletion).get_json()['code'] == 'parent_deleted'
    assert _restore(authed_client, root, parent_deletion).status_code == 200

    db_session.expire_all()
    db_session.get(Goal, parent).level.max_children = 0
    db_session.commit()
    assert _restore(authed_client, root, child_deletion).get_json()['code'] == 'parent_full'
    db_session.get(Goal, parent).level.max_children = None
    db_session.get(GoalDeletion, child_deletion).deleted_at -= timedelta(hours=25)
    db_session.commit()
    late = _restore(authed_client, root, child_deletion)
    assert (late.status_code, late.get_json()['code']) == (410, 'restore_expired')
    assert _restore(authed_client, root, 'unknown').status_code == 404


def test_another_user_cannot_undo_it(authed_client, db_session, sample_ultimate_goal):
    root = sample_ultimate_goal.id
    deletion_id = _delete(authed_client, root, _create_goal(authed_client, root, root)['id'])['deletion_id']
    other = User(id=str(uuid.uuid4()), username='other', email='other@example.com')
    other.set_password('Password123!')
    db_session.add(other)
    db_session.flush()
    db_session.get(GoalDeletion, deletion_id).user_id = other.id
    db_session.commit()
    assert _restore(authed_client, root, deletion_id).status_code == 404


def test_deleting_the_last_open_child_is_reported_not_acted_on(authed_client, db_session, sample_ultimate_goal):
    root = sample_ultimate_goal.id
    parent = _create_goal(authed_client, root, root, name='Parent', type='LongTermGoal', completion_condition='children')['id']
    done, open_ = (_create_goal(authed_client, root, parent)['id'] for _ in range(2))
    assert _delete(authed_client, root, _create_goal(authed_client, root, parent)['id'])['parent_ready_to_complete'] is None
    authed_client.patch(f'/api/{root}/goals/{done}/complete', json={'completed': True})
    assert _delete(authed_client, root, open_)['parent_ready_to_complete'] == {'id': parent, 'name': 'Parent'}
    db_session.expire_all()
    assert db_session.get(Goal, parent).completed is False


def test_a_goal_completed_on_the_deleted_goals_evidence_follows_it(
    authed_client, db_session, sample_ultimate_goal, sample_activity_definition,
):
    root = sample_ultimate_goal
    parent = _create_goal(authed_client, root.id, root.id, _threshold(sample_activity_definition), type='LongTermGoal')['id']
    child = _create_goal(authed_client, root.id, parent, activity_ids=[sample_activity_definition.id])['id']
    # Leave only the child's link as the parent's evidence.
    from models import activity_goal_associations as links
    db_session.execute(links.delete().where(links.c.goal_id == parent))
    db_session.commit()
    instance = _instance(db_session, _session(db_session, root), sample_activity_definition, [{'Weight': 230, 'Reps': 1}])
    _complete(authed_client, root.id, instance)
    db_session.expire_all()
    assert db_session.get(Goal, parent).completed is True

    deletion = _delete(authed_client, root.id, child)
    db_session.expire_all()
    assert db_session.get(Goal, parent).completed is False
    assert _restore(authed_client, root.id, deletion['deletion_id']).status_code == 200
    db_session.expire_all()
    assert db_session.get(Goal, parent).completed is True


def test_a_restored_goal_comes_back_through_the_sync_feed(client, authed_client, db_session, sample_ultimate_goal):
    root, headers = sample_ultimate_goal.id, authed_client.headers
    goal = _create_goal(authed_client, root, root)['id']
    _, cursor = _snapshot(client, headers)
    deletion = _delete(authed_client, root, goal)
    changes, cursor = _changes(client, headers, cursor)
    assert changes[('goal', goal)]['deleted'] is True
    _restore(authed_client, root, deletion['deletion_id'])
    changes, _ = _changes(client, headers, cursor)
    assert changes[('goal', goal)]['deleted'] is False
