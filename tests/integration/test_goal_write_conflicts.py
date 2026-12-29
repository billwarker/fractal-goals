"""A goal changed by someone else in the middle of a request: the request runs again on fresh data."""
import uuid

import pytest
from sqlalchemy import event, text
from sqlalchemy.orm import Session

import models
from models import Goal, IdempotencyRecord, SyncFieldEdit
from services._completion_context import _track_goal_uncompletion
from services.goal_service import GoalService
from tests.conftest import session_headers_for


@pytest.fixture
def tree(db_session, test_user, sample_goal_hierarchy):
    """The fixture's root, two goals under it, and one under the first."""
    root = sample_goal_hierarchy['ultimate']
    parent, other = [Goal(id=str(uuid.uuid4()), name=name, parent_id=root.id, root_id=root.id, owner_id=test_user.id)
                     for name in ('Parent', 'New parent')]
    edited = Goal(id=str(uuid.uuid4()), name='Edited', parent_id=parent.id, root_id=root.id, owner_id=test_user.id)
    db_session.add_all([parent, other, edited])
    db_session.commit()
    return root.id, edited.id, other.id


@pytest.fixture
def change_elsewhere():
    """Change a goal from another connection just before the request saves it, `times` times."""
    listeners = []

    def arrange(goal_id, times=1):
        seen = []

        def before_flush(session, _context, _instances):
            if len(seen) >= times or not any(isinstance(row, Goal) and row.id == goal_id for row in session.dirty):
                return
            seen.append(goal_id)
            with models.get_engine().begin() as other:
                other.execute(text("SET LOCAL lock_timeout = '2s'"))
                other.execute(text(
                    "UPDATE goals SET description = 'From elsewhere', row_version = row_version + 1 WHERE id = :id"
                ), {'id': goal_id})

        event.listen(Session, 'before_flush', before_flush)
        listeners.append(before_flush)
        return seen

    yield arrange
    for listener in listeners:
        event.remove(Session, 'before_flush', listener)


def test_an_edit_keeps_both_changes(client, db_session, test_user, tree, change_elsewhere):
    root_id, goal_id, _ = tree
    seen = change_elsewhere(goal_id, times=2)
    response = client.put(
        f'/api/{root_id}/goals/{goal_id}', headers=session_headers_for(test_user),
        json={'name': 'Renamed', '_edited_at': '2026-01-02T03:04:05Z'},
    )
    assert response.status_code == 200, response.get_json()
    assert len(seen) == 2
    db_session.expire_all()
    goal = db_session.get(Goal, goal_id)
    assert (goal.name, goal.description) == ('Renamed', 'From elsewhere')
    # The sync details are taken out of the body on the first try; the last one must still have them.
    assert db_session.get(SyncFieldEdit, ('goal', goal_id, 'name')).edited_at.isoformat() == '2026-01-02T03:04:05'


@pytest.mark.parametrize('method, path, body', [
    ('put', '/api/goals/{goal}', {'name': 'Renamed'}),
    ('patch', '/api/{root}/goals/{goal}/complete', {'completed': True}),
    ('patch', '/api/{root}/goals/{goal}/pause', {'paused': True}),
    ('patch', '/api/{root}/goals/{goal}/move', {'new_parent_id': '{other}'}),
    ('put', '/api/{root}/goals/{goal}/condition', {'completion_condition': 'children'}),
    ('delete', '/api/{root}/goals/{goal}', None),
    ('delete', '/api/goals/{goal}', None),
])
def test_other_changes_run_again(client, test_user, tree, change_elsewhere, method, path, body):
    root_id, goal_id, other_id = tree
    seen = change_elsewhere(goal_id)
    fill = {'root': root_id, 'goal': goal_id, 'other': other_id}
    body = body and {key: value.format(**fill) if isinstance(value, str) else value for key, value in body.items()}
    response = getattr(client, method)(path.format(**fill), headers=session_headers_for(test_user), json=body)
    assert response.status_code == 200, response.get_json()
    assert len(seen) == 1


def test_it_gives_up_after_a_few_tries(client, db_session, test_user, tree, change_elsewhere):
    root_id, goal_id, _ = tree
    seen = change_elsewhere(goal_id, times=100)
    response = client.put(
        f'/api/{root_id}/goals/{goal_id}', headers=session_headers_for(test_user), json={'name': 'Renamed'},
    )
    assert response.status_code == 500
    assert 1 < len(seen) < 10
    db_session.expire_all()
    assert db_session.get(Goal, goal_id).name == 'Edited'


def test_a_repeated_request_still_answers_once(client, db_session, test_user, tree, change_elsewhere):
    root_id, goal_id, _ = tree
    seen = change_elsewhere(goal_id)
    marks = []

    def watch(_connection, _cursor, statement, parameters, *_):
        if statement.startswith('UPDATE idempotency_records') and 'committed' in str(parameters):
            marks.append(statement)

    event.listen(models.get_engine(), 'before_cursor_execute', watch)
    try:
        headers = {**session_headers_for(test_user), 'Idempotency-Key': 'renames-once'}
        answers = [client.put(f'/api/{root_id}/goals/{goal_id}', headers=headers, json={'name': 'Renamed'}) for _ in range(2)]
    finally:
        event.remove(models.get_engine(), 'before_cursor_execute', watch)
    assert [answer.status_code for answer in answers] == [200, 200]
    assert answers[1].headers['Idempotent-Replayed'] == 'true'
    # The refused try left no mark; the one that saved did.
    assert (len(seen), len(marks)) == (1, 1)
    assert db_session.get(IdempotencyRecord, (test_user.id, 'renames-once')).status == 'done'


def test_a_refused_try_announces_nothing(client, monkeypatch, test_user, tree, change_elsewhere):
    root_id, goal_id, _ = tree
    seen = change_elsewhere(goal_id)
    update = GoalService.update_fractal_goal
    tries = []

    def update_and_announce(self, *args, **kwargs):
        tries.append(args)
        _track_goal_uncompletion({'id': f'try-{len(tries)}', 'name': 'Goal'})
        return update(self, *args, **kwargs)

    monkeypatch.setattr(GoalService, 'update_fractal_goal', update_and_announce)
    response = client.put(
        f'/api/{root_id}/goals/{goal_id}', headers=session_headers_for(test_user), json={'name': 'Renamed'},
    )
    assert (response.status_code, len(seen)) == (200, 1)
    assert [goal['id'] for goal in response.get_json()['goal_changes']['uncompleted']] == ['try-2']
