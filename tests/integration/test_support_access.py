"""Admin support sessions: viewing an account as its owner (blueprints/support_access.py)."""
import json
import uuid
from datetime import timedelta

import pytest

from blueprints.support_access import SUPPORT_DENIED_BLUEPRINTS, SUPPORT_READING_POSTS, SUPPORT_SESSION_HEADER
from models import AdminAuditEvent, AdminSupportSession, EventLog, Goal, GoalLevel, utc_now
from services.events import event_bus
from tests.integration.test_admin_api import admin_user, auth_headers_for  # noqa: F401  (fixture)
from tests.integration.test_demo_access import _protected_rules, _url, full_app  # noqa: F401  (fixture)


def start_support_session(client, admin, target, mode='read_only', root_id=None):
    response = client.post(
        '/api/admin/support-sessions',
        headers=auth_headers_for(admin),
        data=json.dumps({'user_id': target.id, 'mode': mode, 'root_id': root_id}),
        content_type='application/json',
    )
    assert response.status_code == 201, response.get_json()
    return response.get_json()


def support_headers(client, admin, target, mode='read_only', root_id=None):
    """The admin's own credentials plus a fresh support session on `target`."""
    support_session = start_support_session(client, admin, target, mode, root_id)
    return {**auth_headers_for(admin), SUPPORT_SESSION_HEADER: support_session['id']}


def _audit_actions(db_session, admin, target):
    return [row.action for row in db_session.query(AdminAuditEvent).filter_by(
        actor_user_id=admin.id, target_user_id=target.id,
    ).order_by(AdminAuditEvent.created_at).all()]


@pytest.mark.integration
class TestSupportSessionLifecycle:
    def test_only_admins_start_sessions(self, client, test_user, admin_user):  # noqa: F811
        response = client.post(
            '/api/admin/support-sessions',
            headers=auth_headers_for(test_user),
            data=json.dumps({'user_id': admin_user.id, 'mode': 'read_only'}),
            content_type='application/json',
        )
        assert response.status_code == 403

    def test_start_rejects_other_owners_fractal(self, client, db_session, admin_user, test_user):  # noqa: F811
        admin_root = Goal(id=str(uuid.uuid4()), name='Admin root', owner_id=admin_user.id, parent_id=None)
        db_session.add(admin_root)
        db_session.commit()
        response = client.post(
            '/api/admin/support-sessions',
            headers=auth_headers_for(admin_user),
            data=json.dumps({'user_id': test_user.id, 'mode': 'read_only', 'root_id': admin_root.id}),
            content_type='application/json',
        )
        assert response.status_code == 404

    def test_reads_are_audited_once_per_session(self, client, db_session, admin_user, test_user, sample_ultimate_goal):  # noqa: F811
        headers = support_headers(client, admin_user, test_user, root_id=sample_ultimate_goal.id)
        for _ in range(3):
            assert client.get(f'/api/{sample_ultimate_goal.id}/goals', headers=headers).status_code == 200
        assert _audit_actions(db_session, admin_user, test_user) == ['support_session_started']

    def test_ended_and_expired_sessions_stop_working(self, client, db_session, admin_user, test_user, sample_ultimate_goal):  # noqa: F811
        support_session = start_support_session(client, admin_user, test_user)
        headers = {**auth_headers_for(admin_user), SUPPORT_SESSION_HEADER: support_session['id']}
        url = f'/api/{sample_ultimate_goal.id}/goals'
        assert client.get(url, headers=headers).status_code == 200

        end = client.post(f"/api/admin/support-sessions/{support_session['id']}/end", headers=auth_headers_for(admin_user))
        assert end.status_code == 200
        ended = client.get(url, headers=headers)
        assert ended.status_code == 403
        assert ended.get_json()['code'] == 'support_session_ended'
        assert client.get(f"/api/admin/support-sessions/{support_session['id']}", headers=auth_headers_for(admin_user)).status_code == 404

        other = start_support_session(client, admin_user, test_user)
        row = db_session.get(AdminSupportSession, other['id'])
        row.expires_at = utc_now() - timedelta(minutes=1)
        db_session.commit()
        expired = client.get(url, headers={**auth_headers_for(admin_user), SUPPORT_SESSION_HEADER: other['id']})
        assert expired.get_json()['code'] == 'support_session_ended'
        assert _audit_actions(db_session, admin_user, test_user) == [
            'support_session_started', 'support_session_ended', 'support_session_started',
        ]

    def test_another_admins_session_is_refused(self, client, db_session, admin_user, test_user, sample_ultimate_goal):  # noqa: F811
        support_session = start_support_session(client, admin_user, test_user)
        second_admin = type(admin_user)(
            id=str(uuid.uuid4()), username='second_admin', email='second@example.com', role='admin',
            terms_accepted_version=admin_user.terms_accepted_version,
            privacy_accepted_version=admin_user.privacy_accepted_version,
        )
        second_admin.set_password('Password123')
        db_session.add(second_admin)
        db_session.commit()
        response = client.get(
            f'/api/{sample_ultimate_goal.id}/goals',
            headers={**auth_headers_for(second_admin), SUPPORT_SESSION_HEADER: support_session['id']},
        )
        assert response.status_code == 403

    def test_a_demoted_admin_loses_the_session(self, client, db_session, admin_user, test_user, sample_ultimate_goal):  # noqa: F811
        headers = support_headers(client, admin_user, test_user)
        admin_user.role = 'user'
        db_session.commit()
        assert client.get(f'/api/{sample_ultimate_goal.id}/goals', headers=headers).status_code == 403


@pytest.mark.integration
class TestSupportSessionRequests:
    def test_read_only_refuses_writes(self, client, db_session, admin_user, test_user, sample_ultimate_goal):  # noqa: F811
        headers = support_headers(client, admin_user, test_user)
        response = client.post(
            f'/api/{sample_ultimate_goal.id}/goals', headers=headers,
            data=json.dumps({'name': 'Blocked', 'type': 'LongTermGoal', 'parent_id': sample_ultimate_goal.id}),
            content_type='application/json',
        )
        assert response.status_code == 403
        assert response.get_json()['code'] == 'support_read_only'
        assert db_session.query(Goal).filter_by(name='Blocked').count() == 0

    def test_read_write_writes_as_owner_and_audited(self, client, db_session, admin_user, test_user, sample_ultimate_goal):  # noqa: F811
        headers = support_headers(client, admin_user, test_user, mode='read_write')
        emitted = []
        event_bus.subscribe('goal.created', emitted.append)
        try:
            response = client.post(
                f'/api/{sample_ultimate_goal.id}/goals', headers=headers,
                data=json.dumps({'name': 'Support made', 'type': 'LongTermGoal', 'parent_id': sample_ultimate_goal.id}),
                content_type='application/json',
            )
        finally:
            event_bus.unsubscribe('goal.created', emitted.append)
        assert response.status_code == 201, response.get_json()
        goal = db_session.query(Goal).filter_by(name='Support made').one()
        assert goal.owner_id == test_user.id
        assert _audit_actions(db_session, admin_user, test_user) == ['support_session_started', 'support_write']
        # The event log (services/event_logger.py) stores what the event captured.
        assert [event.support_session_id for event in emitted] == [headers[SUPPORT_SESSION_HEADER]]

    def test_owner_sees_support_changes_but_not_who(self, client, db_session, admin_user, test_user, sample_goal_hierarchy):  # noqa: F811
        root = sample_goal_hierarchy['ultimate']
        child = sample_goal_hierarchy['short_term']
        support_session = start_support_session(client, admin_user, test_user, mode='read_write')
        db_session.add_all([
            EventLog(root_id=root.id, event_type='goal.created', entity_type='goal', entity_id=child.id,
                     description='Created', support_session_id=support_session['id']),
            EventLog(root_id=root.id, event_type='goal.updated', entity_type='goal', entity_id=root.id,
                     description='Owner edit'),
        ])
        db_session.commit()
        owner = auth_headers_for(test_user)

        logs = client.get(f'/api/{root.id}/logs', headers=owner).get_json()
        by_entity = {entry['entity_id']: entry['changed_by_support'] for entry in logs['logs']}
        assert by_entity == {child.id: True, root.id: False}
        assert admin_user.id not in json.dumps(logs) and support_session['id'] not in json.dumps(logs)

        timeline = client.get(f'/api/{root.id}/goals/{root.id}/timeline?include_children=true', headers=owner).get_json()
        marks = {
            entry['entity_id']: entry.get('changed_by_support', False)
            for entry in timeline['entries'] if entry['event_type'] == 'goal.created'
        }
        assert marks[child.id] is True
        assert marks[root.id] is False
        assert admin_user.id not in json.dumps(timeline)

    def test_user_wide_reads_run_as_the_target(self, client, db_session, admin_user, test_user, sample_ultimate_goal):  # noqa: F811
        system = GoalLevel(id=str(uuid.uuid4()), name='Mid Term Goal', rank=2, owner_id=None, color='#111111', icon='circle')
        friend = GoalLevel(id=str(uuid.uuid4()), name='Mid Term Goal', rank=2, owner_id=test_user.id, root_id=None, color='#bb3344', icon='star')
        mine = GoalLevel(id=str(uuid.uuid4()), name='Mid Term Goal', rank=2, owner_id=admin_user.id, root_id=None, color='#112244', icon='diamond')
        db_session.add_all([system, friend, mine])
        db_session.commit()
        headers = support_headers(client, admin_user, test_user)

        levels = client.get(f'/api/goal-levels?root_id={sample_ultimate_goal.id}', headers=headers)
        assert levels.status_code == 200
        assert {level['name']: level['icon'] for level in levels.get_json()}['Mid Term Goal'] == 'star'

        fractals = client.get('/api/goals', headers=headers)
        assert fractals.status_code == 200
        assert [item['id'] for item in fractals.get_json()] == [sample_ultimate_goal.id]

        metrics = client.get(f'/api/goals/{sample_ultimate_goal.id}/metrics', headers=headers)
        assert metrics.status_code == 200

    def test_query_root_must_belong_to_the_target(self, client, db_session, admin_user, test_user):  # noqa: F811
        admin_root = Goal(id=str(uuid.uuid4()), name='Admin root', owner_id=admin_user.id, parent_id=None)
        db_session.add(admin_root)
        db_session.commit()
        headers = support_headers(client, admin_user, test_user)
        assert client.get(f'/api/goal-levels?root_id={admin_root.id}', headers=headers).status_code == 404
        assert client.get(f'/api/{admin_root.id}/goals', headers=headers).status_code == 404

    def test_the_account_itself_stays_the_owners(self, client, admin_user, test_user):  # noqa: F811
        headers = support_headers(client, admin_user, test_user, mode='read_write')
        for method, url in [
            ('GET', '/api/auth/me'),
            ('GET', '/api/auth/devices'),
            ('GET', '/api/storage/connections'),
            ('GET', '/api/sync/cursor'),
            ('GET', '/api/admin/summary'),
        ]:
            response = client.open(url, method=method, headers=headers)
            assert response.status_code == 403, url
            assert response.get_json()['code'] == 'support_not_available', url

    def test_without_the_header_the_admin_is_themselves(self, client, admin_user, test_user, sample_ultimate_goal):  # noqa: F811
        support_headers(client, admin_user, test_user)
        # The old query parameters no longer switch identity.
        response = client.get(
            f'/api/{sample_ultimate_goal.id}/goals?admin_user_id={test_user.id}&admin_mode=read_only',
            headers=auth_headers_for(admin_user),
        )
        assert response.status_code == 404

    def test_route_matrix(self, full_app, db_session, admin_user, test_user, sample_ultimate_goal):  # noqa: F811
        """Every protected route: denied blueprints refuse, read-only never writes, the rest run as the target."""
        client = full_app.test_client()
        headers = support_headers(client, admin_user, test_user)
        goals_before = db_session.query(Goal).count()
        checked = 0
        for rule in _protected_rules(full_app):
            blueprint = rule.endpoint.rsplit('.', 1)[0].split('.')[0]
            for method in sorted(rule.methods - {'HEAD', 'OPTIONS'}):
                response = client.open(_url(rule, sample_ultimate_goal.id), method=method, headers=headers, json={})
                label = f'{method} {rule.rule} ({rule.endpoint})'
                body = response.get_json(silent=True)
                body = body if isinstance(body, dict) else {}
                if blueprint in SUPPORT_DENIED_BLUEPRINTS:
                    assert response.status_code == 403 and body.get('code') == 'support_not_available', label
                elif method in ('GET',) or rule.endpoint in SUPPORT_READING_POSTS:
                    assert response.status_code not in (401, 500), label
                    assert body.get('code') not in ('support_read_only', 'support_not_available'), label
                elif response.status_code not in (400, 422):
                    # Validation that runs before authentication refuses an empty body first; either way nothing is written.
                    assert response.status_code == 403 and body.get('code') == 'support_read_only', label
                checked += 1
        assert checked > 300
        assert db_session.query(Goal).count() == goals_before
