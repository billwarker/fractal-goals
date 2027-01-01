"""
Integration tests for Auth API endpoints.

Tests cover:
- POST /api/auth/signup - Register a new user
- POST /api/auth/login - Authenticate user (includes lockout behavior)
- POST /api/auth/refresh - Silent token refresh
- GET /api/auth/me - Get current user info
- PATCH /api/auth/preferences - Update user preferences
- PUT /api/auth/account/password - Change password
- PUT /api/auth/account/email - Change email  
- PUT /api/auth/account/username - Change username
- DELETE /api/auth/account - Delete account
"""

import pytest
import json
from sqlalchemy import event
from datetime import datetime, timedelta, timezone
from urllib.parse import parse_qs, urlparse
from config import config
from models import PasswordResetToken, Program, ProgramBlock, ProgramDay, ProgramDayStatusOverride, User, utc_now
from services.admin_service import hash_invite_key
from services.email_service import EmailService, TEST_EMAIL_OUTBOX
from services.quota_service import TIER_DEFAULT_LIMITS_SETTING_KEY
from services.user_service import UserService
from tests.conftest import session_token_for


def create_invite_key(db_session, raw_key='fg_invite_test'):
    from models import SignupInviteKey
    invite = SignupInviteKey(key_hash=hash_invite_key(raw_key), label='Test invite')
    db_session.add(invite)
    db_session.commit()
    return raw_key


@pytest.mark.integration
class TestSignupEndpoint:
    """Test user registration endpoint."""
    
    def test_signup_success(self, client, db_session):
        """Test successful user registration."""
        from models import AppSetting

        db_session.add(AppSetting(
            key=TIER_DEFAULT_LIMITS_SETTING_KEY,
            value={'storage_limit_bytes': {'free': 222222222}},
        ))
        db_session.commit()
        invite_key = create_invite_key(db_session)
        payload = {
            'username': 'newuser',
            'email': 'newuser@example.com',
            'password': 'Securepassword123',
            'invite_key': invite_key,
            'accepted_terms': True,
            'terms_version': config.TERMS_VERSION,
            'privacy_version': config.PRIVACY_VERSION,
        }
        response = client.post(
            '/api/auth/signup',
            data=json.dumps(payload),
            content_type='application/json'
        )
        assert response.status_code == 201
        data = json.loads(response.data)
        assert data['username'] == 'newuser'
        assert data['email'] == 'newuser@example.com'
        assert 'id' in data
        assert data['storage_limit_bytes'] == 222222222
        # Password should never be returned
        assert 'password' not in data
        assert 'password_hash' not in data
    
    def test_signup_duplicate_username(self, client, test_user, db_session):
        """Test signup with existing username fails."""
        invite_key = create_invite_key(db_session, 'fg_invite_dup_user')
        payload = {
            'username': 'testuser',  # Same as test_user
            'email': 'different@example.com',
            'password': 'Securepassword123',
            'invite_key': invite_key,
            'accepted_terms': True,
            'terms_version': config.TERMS_VERSION,
            'privacy_version': config.PRIVACY_VERSION,
        }
        response = client.post(
            '/api/auth/signup',
            data=json.dumps(payload),
            content_type='application/json'
        )
        assert response.status_code == 400
        data = json.loads(response.data)
        assert 'error' in data

    def test_signup_rejects_stale_or_fabricated_legal_versions(self, client, db_session):
        invite_key = create_invite_key(db_session, 'fg_invite_stale_legal')
        response = client.post('/api/auth/signup', json={
            'username': 'stalelegal',
            'email': 'stalelegal@example.com',
            'password': 'Securepassword123',
            'invite_key': invite_key,
            'accepted_terms': True,
            'terms_version': 'banana',
            'privacy_version': config.PRIVACY_VERSION,
        })

        assert response.status_code == 409
        assert 'reload' in response.get_json()['error'].lower()
        assert db_session.query(User).filter_by(email='stalelegal@example.com').first() is None
    
    def test_signup_duplicate_email(self, client, test_user, db_session):
        """Test signup with existing email fails."""
        invite_key = create_invite_key(db_session, 'fg_invite_dup_email')
        payload = {
            'username': 'differentuser',
            'email': 'test@example.com',  # Same as test_user
            'password': 'Securepassword123',
            'invite_key': invite_key,
            'accepted_terms': True,
            'terms_version': config.TERMS_VERSION,
            'privacy_version': config.PRIVACY_VERSION,
        }
        response = client.post(
            '/api/auth/signup',
            data=json.dumps(payload),
            content_type='application/json'
        )
        assert response.status_code == 400
        data = json.loads(response.data)
        assert 'error' in data
    
    def test_signup_invalid_email(self, client):
        """Test signup with invalid email format fails."""
        payload = {
            'username': 'newuser',
            'email': 'not-an-email',
            'password': 'Securepassword123',
            'invite_key': 'fg_invite_invalid_email',
            'accepted_terms': True,
            'terms_version': config.TERMS_VERSION,
            'privacy_version': config.PRIVACY_VERSION,
        }
        response = client.post(
            '/api/auth/signup',
            data=json.dumps(payload),
            content_type='application/json'
        )
        # Should return 400 for validation error
        assert response.status_code == 400
    
    def test_signup_short_password(self, client):
        """Test signup with password too short fails."""
        payload = {
            'username': 'newuser',
            'email': 'newuser@example.com',
            'password': 'short',  # Less than 8 characters
            'invite_key': 'fg_invite_short_password',
            'accepted_terms': True,
            'terms_version': config.TERMS_VERSION,
            'privacy_version': config.PRIVACY_VERSION,
        }
        response = client.post(
            '/api/auth/signup',
            data=json.dumps(payload),
            content_type='application/json'
        )
        assert response.status_code == 400

    def test_signup_missing_fields(self, client):
        """Test signup with missing fields fails."""
        payload = {
            'username': 'newuser'
            # Missing email and password
        }
        response = client.post(
            '/api/auth/signup',
            data=json.dumps(payload),
            content_type='application/json'
        )
        assert response.status_code == 400


@pytest.mark.integration
class TestLoginEndpoint:
    """Test user login endpoint."""
    
    def test_login_success_with_username(self, client, test_user):
        """Test successful login with username."""
        payload = {
            'username_or_email': 'testuser',
            'password': 'Password123'
        }
        response = client.post(
            '/api/auth/login',
            data=json.dumps(payload),
            content_type='application/json'
        )
        assert response.status_code == 200
        data = json.loads(response.data)
        assert 'token' in data
        assert 'user' in data
        assert data['user']['username'] == 'testuser'
    
    def test_login_success_with_email(self, client, test_user):
        """Test successful login with email."""
        payload = {
            'username_or_email': 'test@example.com',
            'password': 'Password123'
        }
        response = client.post(
            '/api/auth/login',
            data=json.dumps(payload),
            content_type='application/json'
        )
        assert response.status_code == 200
        data = json.loads(response.data)
        assert 'token' in data

    def test_login_success_case_insensitive_username_and_email(self, client, test_user):
        """Username and email login should match regardless of capitalization (e.g. mobile autocapitalize)."""
        for identifier in ('Testuser', 'TESTUSER', 'Test@Example.com'):
            response = client.post(
                '/api/auth/login',
                data=json.dumps({
                    'username_or_email': identifier,
                    'password': 'Password123',
                }),
                content_type='application/json',
            )
            assert response.status_code == 200
            data = json.loads(response.data)
            assert data['user']['username'] == 'testuser'

    def test_login_matches_legacy_mixed_case_stored_email(self, client, db_session, test_user):
        """Accounts whose stored email kept its original casing still log in by email in any case."""
        test_user.email = 'Test@Example.com'
        db_session.commit()
        for identifier in ('test@example.com', 'Test@Example.com'):
            response = client.post(
                '/api/auth/login',
                data=json.dumps({
                    'username_or_email': identifier,
                    'password': 'Password123',
                }),
                content_type='application/json',
            )
            assert response.status_code == 200

    def test_login_sets_http_only_cookie(self, client, test_user):
        """Login should set a browser cookie that can authenticate follow-up requests."""
        from config import config

        response = client.post(
            '/api/auth/login',
            data=json.dumps({
                'username_or_email': 'testuser',
                'password': 'Password123'
            }),
            content_type='application/json'
        )

        assert response.status_code == 200
        cookie_header = response.headers.get('Set-Cookie', '')
        assert config.AUTH_COOKIE_NAME in cookie_header
        assert 'HttpOnly' in cookie_header
        assert 'Max-Age' not in cookie_header

        me_response = client.get('/api/auth/me')
        assert me_response.status_code == 200
        assert json.loads(me_response.data)['username'] == 'testuser'

    def test_login_remember_me_sets_persistent_cookie(self, client, test_user):
        """Remember-me login should persist auth and CSRF cookies on this device."""
        from config import config

        response = client.post(
            '/api/auth/login',
            data=json.dumps({
                'username_or_email': 'testuser',
                'password': 'Password123',
                'remember_me': True,
            }),
            content_type='application/json'
        )

        assert response.status_code == 200
        data = json.loads(response.data)
        assert data['remember_me'] is True

        cookie_headers = response.headers.getlist('Set-Cookie')
        auth_cookie = next(header for header in cookie_headers if config.AUTH_COOKIE_NAME in header)
        csrf_cookie = next(header for header in cookie_headers if config.CSRF_COOKIE_NAME in header)
        assert 'HttpOnly' in auth_cookie
        assert 'Max-Age=' in auth_cookie
        assert 'Max-Age=' in csrf_cookie
    
    def test_login_wrong_password(self, client, test_user):
        """Test login with wrong password fails."""
        payload = {
            'username_or_email': 'testuser',
            'password': 'wrongpassword'
        }
        response = client.post(
            '/api/auth/login',
            data=json.dumps(payload),
            content_type='application/json'
        )
        assert response.status_code == 401
        data = json.loads(response.data)
        assert 'error' in data
    
    def test_login_nonexistent_user(self, client):
        """Test login with nonexistent user fails."""
        payload = {
            'username_or_email': 'nonexistent',
            'password': 'anypassword'
        }
        response = client.post(
            '/api/auth/login',
            data=json.dumps(payload),
            content_type='application/json'
        )
        assert response.status_code == 401
    
    def test_login_inactive_user(self, client, db_session, test_user):
        """Test login with inactive user fails."""
        # Deactivate the user
        test_user.is_active = False
        db_session.commit()
        
        payload = {
            'username_or_email': 'testuser',
            'password': 'Password123'
        }
        response = client.post(
            '/api/auth/login',
            data=json.dumps(payload),
            content_type='application/json'
        )
        assert response.status_code == 403
        data = json.loads(response.data)
        assert 'suspended' in data['error'].lower()

    def test_suspended_user_token_cannot_access_me(self, client, db_session, test_user):
        """Suspension invalidates existing authenticated access."""
        response = client.post(
            '/api/auth/login',
            data=json.dumps({
                'username_or_email': 'testuser',
                'password': 'Password123',
            }),
            content_type='application/json',
        )
        assert response.status_code == 200

        test_user.is_active = False
        db_session.commit()

        me_response = client.get('/api/auth/me')
        assert me_response.status_code == 403
        data = json.loads(me_response.data)
        assert 'suspended' in data['error'].lower()

    def test_login_empty_body(self, client):
        """Test login without JSON payload fails."""
        response = client.post(
            '/api/auth/login',
            data=json.dumps({}),
            content_type='application/json'
        )
        assert response.status_code == 400


@pytest.mark.integration
class TestPasswordResetEndpoint:
    def test_forgot_password_is_enumeration_safe_for_unknown_email(self, client, db_session):
        EmailService.clear_test_outbox()
        response = client.post(
            '/api/auth/password/forgot',
            data=json.dumps({'email': 'nobody@example.com'}),
            content_type='application/json',
        )

        assert response.status_code == 200
        assert TEST_EMAIL_OUTBOX == []
        assert db_session.query(PasswordResetToken).count() == 0

    def test_password_reset_flow(self, client, db_session, test_user):
        EmailService.clear_test_outbox()
        response = client.post(
            '/api/auth/password/forgot',
            data=json.dumps({'email': test_user.email}),
            content_type='application/json',
        )

        assert response.status_code == 200
        assert len(TEST_EMAIL_OUTBOX) == 1
        reset_url = TEST_EMAIL_OUTBOX[0]['text'].splitlines()[3]
        raw_token = parse_qs(urlparse(reset_url).query)['token'][0]
        stored_token = db_session.query(PasswordResetToken).one()
        assert stored_token.user_id == test_user.id
        assert stored_token.token_hash != raw_token

        reset_response = client.post(
            '/api/auth/password/reset',
            data=json.dumps({'token': raw_token, 'new_password': 'Newpassword456'}),
            content_type='application/json',
        )
        assert reset_response.status_code == 200

        db_session.refresh(stored_token)
        assert stored_token.used_at is not None

        reused_response = client.post(
            '/api/auth/password/reset',
            data=json.dumps({'token': raw_token, 'new_password': 'Anotherpass789'}),
            content_type='application/json',
        )
        assert reused_response.status_code == 400

        login_response = client.post(
            '/api/auth/login',
            data=json.dumps({'username_or_email': 'testuser', 'password': 'Newpassword456'}),
            content_type='application/json',
        )
        assert login_response.status_code == 200

    def test_password_reset_rejects_expired_token(self, client, db_session, test_user):
        EmailService.clear_test_outbox()
        client.post(
            '/api/auth/password/forgot',
            data=json.dumps({'email': test_user.email}),
            content_type='application/json',
        )
        reset_url = TEST_EMAIL_OUTBOX[0]['text'].splitlines()[3]
        raw_token = parse_qs(urlparse(reset_url).query)['token'][0]
        stored_token = db_session.query(PasswordResetToken).one()
        stored_token.expires_at = utc_now() - timedelta(minutes=1)
        db_session.commit()

        response = client.post(
            '/api/auth/password/reset',
            data=json.dumps({'token': raw_token, 'new_password': 'Newpassword456'}),
            content_type='application/json',
        )
        assert response.status_code == 400

    def test_forgot_password_email_cooldown_suppresses_duplicate_send(self, client, db_session, test_user):
        EmailService.clear_test_outbox()
        first = client.post(
            '/api/auth/password/forgot',
            data=json.dumps({'email': test_user.email}),
            content_type='application/json',
            environ_base={'REMOTE_ADDR': '198.51.100.10'},
        )
        second = client.post(
            '/api/auth/password/forgot',
            data=json.dumps({'email': test_user.email}),
            content_type='application/json',
            environ_base={'REMOTE_ADDR': '198.51.100.10'},
        )

        assert first.status_code == 200
        assert second.status_code == 200
        assert len(TEST_EMAIL_OUTBOX) == 1
        assert db_session.query(PasswordResetToken).filter_by(user_id=test_user.id).count() == 1

    def test_forgot_password_rate_limit_counts_invalid_payloads(self, client):
        responses = [
            client.post(
                '/api/auth/password/forgot',
                json={'email': 'not-an-email'},
                environ_base={'REMOTE_ADDR': '198.51.100.11'},
            )
            for _ in range(6)
        ]

        assert [response.status_code for response in responses[:5]] == [400, 400, 400, 400, 400]
        assert responses[5].status_code == 429

    def test_reset_password_rate_limit_counts_invalid_payloads(self, client):
        responses = [
            client.post(
                '/api/auth/password/reset',
                json={'token': 'short', 'new_password': 'weak'},
                environ_base={'REMOTE_ADDR': '198.51.100.12'},
            )
            for _ in range(6)
        ]

        assert [response.status_code for response in responses[:5]] == [400, 400, 400, 400, 400]
        assert responses[5].status_code == 429


@pytest.mark.integration
class TestMeEndpoint:
    """Test get current user endpoint."""
    
    def test_get_me_success(self, authed_client):
        """Test getting current user info."""
        response = authed_client.get('/api/auth/me')
        assert response.status_code == 200
        data = json.loads(response.data)
        assert data['username'] == 'testuser'
        assert 'email' in data
        assert data['membership_tier'] == 'free'

    def test_get_account_usage_success(self, authed_client, sample_ultimate_goal):
        """Test getting membership and quota usage."""
        response = authed_client.get('/api/auth/account/usage')
        assert response.status_code == 200
        data = json.loads(response.data)
        assert data['tier'] == 'free'
        assert data['unlimited'] is False
        assert data['usage']['fractals'] == 1
        assert data['limits']['activity_instances'] == 500
        assert data['limits']['metrics'] == 20
        assert data['limits']['session_templates'] == 10
        assert data['scope'] == 'account'

        scoped_response = authed_client.get(f'/api/auth/account/usage?root_ids={sample_ultimate_goal.id}')
        assert scoped_response.status_code == 200
        scoped_data = json.loads(scoped_response.data)
        assert scoped_data['scope'] == 'fractals'
        assert scoped_data['root_ids'] == [sample_ultimate_goal.id]
        assert scoped_data['usage']['fractals'] == 1
    
    def test_get_me_without_auth(self, client):
        """Test getting user info without authentication fails."""
        response = client.get('/api/auth/me')
        assert response.status_code == 401

    def test_logout_clears_cookie(self, client, test_user):
        """Logout should clear cookie-backed authentication."""
        from config import config

        client.post(
            '/api/auth/login',
            data=json.dumps({
                'username_or_email': 'testuser',
                'password': 'Password123'
            }),
            content_type='application/json'
        )
        csrf_cookie = client.get_cookie(config.CSRF_COOKIE_NAME)

        logout_response = client.post(
            '/api/auth/logout',
            headers={config.CSRF_HEADER_NAME: csrf_cookie.value},
        )
        assert logout_response.status_code == 200
        assert client.get('/api/auth/me').status_code == 401


@pytest.mark.integration
class TestPreferencesEndpoint:
    """Test user preferences endpoint."""
    
    def test_update_preferences(self, authed_client):
        """Test updating user preferences."""
        payload = {
            'preferences': {
                'theme': 'dark',
                'timezone': 'America/New_York'
            }
        }
        response = authed_client.patch(
            '/api/auth/preferences',
            data=json.dumps(payload),
            content_type='application/json'
        )
        assert response.status_code == 200
        data = json.loads(response.data)
        # Response should contain the user object with preferences key
        assert 'id' in data  # User object returned
        assert 'preferences' in data  # Preferences field exists

    def test_appearance_preference_is_stored_with_defaults(self, authed_client):
        response = authed_client.patch('/api/auth/preferences', json={
            'preferences': {'appearance': {'mode': 'schedule', 'darkFrom': '21:30'}},
        })
        assert response.status_code == 200
        assert response.get_json()['preferences']['appearance'] == {
            'mode': 'schedule', 'darkFrom': '21:30', 'lightFrom': '07:00',
        }

    @pytest.mark.parametrize('appearance', [
        {'mode': 'sepia'},
        {'mode': 'schedule', 'darkFrom': '24:00'},
        {'mode': 'schedule', 'lightFrom': '7:00'},
        {'mode': 'light', 'extra': True},
        'dark',
    ])
    def test_malformed_appearance_preference_is_rejected(self, authed_client, appearance):
        response = authed_client.patch('/api/auth/preferences', json={'preferences': {'appearance': appearance}})
        assert response.status_code in (400, 422)

    def test_flowtree_views_are_validated_and_merged_per_fractal(self, authed_client):
        first = authed_client.patch('/api/auth/preferences', json={'preferences': {'flowtree_views': {
            'root-a': {
                'goalsViewMode': 'radial',
                'scopedProgramId': 'program-1',
                'viewSettings': {
                    'hideInactiveGoals': True,
                    'semanticZoom': True,
                    'hoverSpotlight': True,
                    'showLevelGuides': True,
                    'showEffortHeatmap': False,
                },
            },
        }}})
        assert first.status_code == 200
        second = authed_client.patch('/api/auth/preferences', json={'preferences': {'flowtree_views': {
            'root-b': {'viewSettings': {'hideCompletedGoals': True}},
        }}})
        assert second.status_code == 200
        assert second.get_json()['preferences']['flowtree_views'] == {
            'root-a': {
                'goalsViewMode': 'radial',
                'scopedProgramId': 'program-1',
                'viewSettings': {
                    'hideInactiveGoals': True,
                    'semanticZoom': True,
                    'hoverSpotlight': True,
                    'showLevelGuides': True,
                    'showEffortHeatmap': False,
                },
            },
            'root-b': {'viewSettings': {'hideCompletedGoals': True}},
        }

    @pytest.mark.parametrize('views', [
        'root-a',
        {'root-a': {'viewSettings': {'hideInactiveGoals': 'yes'}}},
        {'root-a': {'viewSettings': {'unknownFilter': True}}},
        {'root-a': {'goalsViewMode': 'invalid'}},
    ])
    def test_malformed_flowtree_views_are_rejected(self, authed_client, views):
        response = authed_client.patch('/api/auth/preferences', json={'preferences': {'flowtree_views': views}})
        assert response.status_code in (400, 422)

    def test_onboarding_state_uses_optimistic_revision(self, authed_client):
        initial = authed_client.get('/api/auth/onboarding')
        assert initial.status_code == 200
        assert initial.get_json()['revision'] == 0

        updated = authed_client.patch('/api/auth/onboarding', json={
            'revision': 0,
            'status': 'active',
            'visited': ['analytics'],
        })
        assert updated.status_code == 200
        assert updated.get_json()['revision'] == 1

        stale = authed_client.patch('/api/auth/onboarding', json={
            'revision': 0,
            'status': 'dismissed',
        })
        assert stale.status_code == 409
        assert stale.get_json()['current']['revision'] == 1

    def test_onboarding_state_is_isolated_per_new_fractal(self, authed_client, db_session, test_user):
        test_user.membership_tier = 'paid'
        db_session.commit()
        first = authed_client.post('/api/fractals', json={'name': 'First guided fractal'})
        second = authed_client.post('/api/fractals', json={'name': 'Second guided fractal'})
        assert first.status_code == 201
        assert second.status_code == 201
        first_id = first.get_json()['id']
        second_id = second.get_json()['id']

        first_state = authed_client.get('/api/auth/onboarding', query_string={'root_id': first_id})
        second_state = authed_client.get('/api/auth/onboarding', query_string={'root_id': second_id})
        assert first_state.status_code == 200
        assert second_state.status_code == 200
        assert first_state.get_json()['status'] == 'active'
        assert second_state.get_json()['status'] == 'active'
        assert first_state.get_json()['version'] == 3
        assert 'create_fractal' not in first_state.get_json()['substeps']
        assert 'create_fractal' not in first_state.get_json()['steps']
        assert first_state.get_json()['substeps']['make_goal_smart']['specific'] is False

        dismissed = authed_client.patch('/api/auth/onboarding', json={
            'root_id': first_id,
            'revision': 0,
            'status': 'dismissed',
        })
        assert dismissed.status_code == 200
        assert dismissed.get_json()['status'] == 'dismissed'

        unchanged_second = authed_client.get('/api/auth/onboarding', query_string={'root_id': second_id})
        assert unchanged_second.get_json()['status'] == 'active'
        assert unchanged_second.get_json()['revision'] == 0

        deleted = authed_client.delete(f'/api/fractals/{first_id}')
        assert deleted.status_code == 200
        db_session.refresh(test_user)
        root_states = test_user.preferences.get('onboarding_by_root', {})
        assert first_id not in root_states
        assert second_id in root_states

    def test_onboarding_substeps_derive_activity_and_metric_facts(
        self,
        authed_client,
        sample_ultimate_goal,
        sample_activity_definition,
    ):
        response = authed_client.get(
            '/api/auth/onboarding',
            query_string={'root_id': sample_ultimate_goal.id},
        )

        assert response.status_code == 200
        facts = response.get_json()['substeps']['create_activity_metric']
        assert facts['create_activity'] is True
        assert facts['add_metric'] is True
        assert 'choose_structure' not in facts
        assert facts['go_to_manage_activities'] is None

    def test_onboarding_substeps_derive_program_milestones(
        self,
        authed_client,
        db_session,
        sample_ultimate_goal,
    ):
        program = Program(
            root_id=sample_ultimate_goal.id,
            name='Launch plan',
            start_date=datetime.now(timezone.utc),
            end_date=datetime.now(timezone.utc) + timedelta(days=30),
            weekly_schedule={},
        )
        block = ProgramBlock(program=program, name='Foundation')
        day = ProgramDay(program=block.program, name='Day 1')
        override = ProgramDayStatusOverride(
            program=program,
            date=datetime.now(timezone.utc).date(),
            status='complete',
            set_by_user_id=sample_ultimate_goal.owner_id,
        )
        db_session.add_all([program, block, day, override])
        db_session.commit()

        response = authed_client.get(
            '/api/auth/onboarding',
            query_string={'root_id': sample_ultimate_goal.id},
        )

        assert response.status_code == 200
        facts = response.get_json()['substeps']['schedule_program']
        assert facts == {
            'program_created': True,
            'program_block_created': True,
            'program_day_completed': True,
            'program_calendar_day_reviewed': False,
        }

    def test_onboarding_history_checks_return_scalars_instead_of_hydrating_payloads(
        self,
        db_session,
        test_user,
        sample_ultimate_goal,
        sample_activity_instance,
    ):
        sample_activity_instance.data = {"large": "x" * 100_000}
        db_session.commit()

        user_id = test_user.id
        root_id = sample_ultimate_goal.id
        statements = []
        engine = db_session.get_bind()

        def capture_statement(_conn, _cursor, statement, _params, _context, _many):
            statements.append(statement)

        event.listen(engine, "before_cursor_execute", capture_statement)
        try:
            payload, error, status = UserService(db_session).get_onboarding(user_id, root_id)
        finally:
            event.remove(engine, "before_cursor_execute", capture_statement)

        assert status == 200
        assert error is None
        assert payload['substeps']['first_session']['record_values'] is True
        instance_queries = [sql for sql in statements if "FROM activity_instances" in sql]
        session_queries = [sql for sql in statements if "FROM sessions" in sql]
        assert instance_queries
        assert session_queries
        assert all("activity_instances_data" not in sql for sql in instance_queries)
        assert all("sessions_attributes" not in sql for sql in session_queries)
        assert any("compact_jsonb_octet_length" in sql for sql in instance_queries)

    def test_dismissed_onboarding_uses_persisted_facts_without_history_queries(
        self,
        db_session,
        test_user,
        sample_ultimate_goal,
    ):
        root_id = sample_ultimate_goal.id
        test_user.preferences = {
            **(test_user.preferences or {}),
            'onboarding_by_root': {
                root_id: UserService._normalize_onboarding_state({
                    'status': 'dismissed',
                    'completed_steps': ['break_it_down'],
                    'completed_substeps': {
                        'break_it_down': ['child_goal_created'],
                    },
                }),
            },
        }
        db_session.commit()
        user_id = test_user.id
        statements = []
        engine = db_session.get_bind()

        def capture_statement(_conn, _cursor, statement, _params, _context, _many):
            statements.append(statement)

        event.listen(engine, "before_cursor_execute", capture_statement)
        try:
            payload, error, status = UserService(db_session).get_onboarding(user_id, root_id)
        finally:
            event.remove(engine, "before_cursor_execute", capture_statement)

        assert status == 200
        assert error is None
        assert payload['status'] == 'dismissed'
        assert payload['steps']['break_it_down'] is True
        assert payload['substeps']['break_it_down']['child_goal_created'] is True
        assert not any("FROM activity_instances" in sql for sql in statements)
        assert not any("FROM sessions" in sql for sql in statements)
        assert not any("FROM programs" in sql for sql in statements)

    def test_onboarding_achievements_persist_after_qualifying_records_are_removed(
        self,
        authed_client,
        db_session,
        test_user,
        sample_ultimate_goal,
        sample_activity_definition,
    ):
        root_id = sample_ultimate_goal.id
        test_user.preferences = {
            **(test_user.preferences or {}),
            'onboarding_by_root': {
                root_id: UserService._normalize_onboarding_state({'status': 'active'}),
            },
        }
        db_session.commit()

        observed = authed_client.get('/api/auth/onboarding', query_string={'root_id': root_id})
        assert observed.status_code == 200
        assert observed.get_json()['substeps']['create_activity_metric']['create_activity'] is True

        sample_activity_definition.deleted_at = datetime.now(timezone.utc)
        db_session.commit()

        persisted = authed_client.get('/api/auth/onboarding', query_string={'root_id': root_id})
        assert persisted.status_code == 200
        assert persisted.get_json()['substeps']['create_activity_metric']['create_activity'] is True

        db_session.refresh(test_user)
        root_state = test_user.preferences['onboarding_by_root'][root_id]
        assert 'create_activity' in root_state['completed_substeps']['create_activity_metric']

        restarted = authed_client.patch('/api/auth/onboarding', json={
            'root_id': root_id,
            'revision': root_state['revision'],
            'restart': True,
        })
        assert restarted.status_code == 200
        assert restarted.get_json()['status'] == 'active'
        assert restarted.get_json()['substeps']['create_activity_metric']['create_activity'] is True

    def test_cookie_authenticated_write_requires_csrf(self, client, test_user):
        response = client.post(
            '/api/auth/login',
            data=json.dumps({
                'username_or_email': 'testuser',
                'password': 'Password123',
            }),
            content_type='application/json',
        )
        assert response.status_code == 200

        write_response = client.patch(
            '/api/auth/preferences',
            data=json.dumps({'preferences': {'theme': 'dark'}}),
            content_type='application/json',
        )
        assert write_response.status_code == 403
        assert 'csrf' in json.loads(write_response.data)['error'].lower()

    def test_cookie_authenticated_write_accepts_matching_csrf(self, client, test_user):
        from config import config

        login_response = client.post(
            '/api/auth/login',
            data=json.dumps({
                'username_or_email': 'testuser',
                'password': 'Password123',
            }),
            content_type='application/json',
        )
        assert login_response.status_code == 200
        csrf_cookie = client.get_cookie(config.CSRF_COOKIE_NAME)
        assert csrf_cookie is not None

        write_response = client.patch(
            '/api/auth/preferences',
            data=json.dumps({'preferences': {'theme': 'dark'}}),
            content_type='application/json',
            headers={config.CSRF_HEADER_NAME: csrf_cookie.value},
        )
        assert write_response.status_code == 200

    def test_csrf_endpoint_returns_readable_token(self, client, test_user):
        from config import config

        login_response = client.post(
            '/api/auth/login',
            data=json.dumps({
                'username_or_email': 'testuser',
                'password': 'Password123',
            }),
            content_type='application/json',
        )
        assert login_response.status_code == 200

        response = client.get('/api/auth/csrf')

        assert response.status_code == 200
        data = json.loads(response.data)
        csrf_cookie = client.get_cookie(config.CSRF_COOKIE_NAME)
        assert data['csrf_cookie_name'] == config.CSRF_COOKIE_NAME
        assert data['csrf_header_name'] == config.CSRF_HEADER_NAME
        assert data['csrf_token']
        assert response.headers[config.CSRF_HEADER_NAME] == data['csrf_token']
        assert csrf_cookie.value == data['csrf_token']


@pytest.mark.integration
class TestPasswordChangeEndpoint:
    """Test password change endpoint."""
    
    def test_change_password_success(self, authed_client, client, test_user):
        """Test successful password change."""
        payload = {
            'current_password': 'Password123',
            'new_password': 'Newpassword456'
        }
        response = authed_client.put(
            '/api/auth/account/password',
            data=json.dumps(payload),
            content_type='application/json'
        )
        assert response.status_code == 200
        replacement = json.loads(response.data)
        assert replacement['token']
        assert 'fractal_auth_token=' in response.headers.get('Set-Cookie', '')

        # Every earlier session is revoked; the acting device continues with its replacement.
        assert authed_client.get('/api/auth/me').status_code == 401
        assert client.get(
            '/api/auth/me', headers={'Authorization': f"Bearer {replacement['token']}"},
        ).status_code == 200

        # Verify we can login with new password
        login_payload = {
            'username_or_email': 'testuser',
            'password': 'Newpassword456'
        }
        login_response = client.post(
            '/api/auth/login',
            data=json.dumps(login_payload),
            content_type='application/json'
        )
        assert login_response.status_code == 200
    
    def test_change_password_wrong_current(self, authed_client):
        """Test password change with wrong current password fails."""
        payload = {
            'current_password': 'wrongpassword',
            'new_password': 'Newpassword456'
        }
        response = authed_client.put(
            '/api/auth/account/password',
            data=json.dumps(payload),
            content_type='application/json'
        )
        assert response.status_code == 401
        
    def test_change_password_weak_new_password(self, authed_client):
        """Test password change to a weak password fails validation."""
        payload = {
            'current_password': 'Password123',
            'new_password': 'weak' # Fails Strong Password requirements
        }
        response = authed_client.put(
            '/api/auth/account/password',
            data=json.dumps(payload),
            content_type='application/json'
        )
        assert response.status_code == 400


@pytest.mark.integration
class TestEmailChangeEndpoint:
    """Test email change endpoint."""
    
    def test_change_email_success(self, authed_client):
        """Test successful email change."""
        payload = {
            'email': 'newemail@example.com',
            'password': 'Password123'
        }
        response = authed_client.put(
            '/api/auth/account/email',
            data=json.dumps(payload),
            content_type='application/json'
        )
        assert response.status_code == 200
        data = json.loads(response.data)
        assert data['email'] == 'newemail@example.com'
    
    def test_change_email_wrong_password(self, authed_client):
        """Test email change with wrong password fails."""
        payload = {
            'email': 'newemail@example.com',
            'password': 'wrongpassword'
        }
        response = authed_client.put(
            '/api/auth/account/email',
            data=json.dumps(payload),
            content_type='application/json'
        )
        assert response.status_code == 401
    
    def test_change_email_to_existing(self, authed_client, db_session):
        """Test changing email to one that already exists fails."""
        # Create another user with the target email
        from models import User
        other_user = User(
            username='otheruser',
            email='taken@example.com'
        )
        other_user.set_password('password')
        db_session.add(other_user)
        db_session.commit()
        
        payload = {
            'email': 'taken@example.com',
            'password': 'Password123'
        }
        response = authed_client.put(
            '/api/auth/account/email',
            data=json.dumps(payload),
            content_type='application/json'
        )
        assert response.status_code == 400


@pytest.mark.integration
class TestLegalAcceptance:
    def test_outdated_account_is_gated_until_current_documents_are_accepted(
        self,
        authed_client,
        db_session,
        test_user,
    ):
        test_user.terms_accepted_version = None
        test_user.terms_accepted_at = None
        db_session.commit()

        me_response = authed_client.get('/api/auth/me')
        assert me_response.status_code == 200
        assert me_response.get_json()['legal_acceptance_required'] is True

        gated_response = authed_client.get('/api/auth/account/usage')
        assert gated_response.status_code == 403
        assert gated_response.get_json()['code'] == 'legal_acceptance_required'

        stale_response = authed_client.post('/api/auth/legal/acceptance', json={
            'accepted_terms': True,
            'terms_version': 'stale',
            'privacy_version': config.PRIVACY_VERSION,
        })
        assert stale_response.status_code == 409

        accepted_response = authed_client.post('/api/auth/legal/acceptance', json={
            'accepted_terms': True,
            'terms_version': config.TERMS_VERSION,
            'privacy_version': config.PRIVACY_VERSION,
        })
        assert accepted_response.status_code == 200
        assert accepted_response.get_json()['legal_acceptance_required'] is False

        db_session.expire_all()
        accepted_user = db_session.get(User, test_user.id)
        assert accepted_user.terms_accepted_at is not None
        assert accepted_user.privacy_accepted_at is not None


@pytest.mark.integration
class TestAccountDataExport:
    """Self-service portability export promised by the Privacy Policy."""

    def test_export_returns_account_and_content(self, authed_client, test_user):
        response = authed_client.post(
            '/api/auth/account/export',
            data=json.dumps({'password': 'Password123'}),
            content_type='application/json'
        )
        assert response.status_code == 200
        body = response.get_json()

        assert body['schema_version'] == 1
        assert body['generated_at']
        assert body['account']['email'] == test_user.email
        assert isinstance(body['fractals'], list)
        assert isinstance(body['product_events'], list)
        # Served as a download rather than an inline document.
        assert 'attachment' in response.headers.get('Content-Disposition', '')

    def test_export_requires_the_account_password(self, authed_client):
        response = authed_client.post(
            '/api/auth/account/export',
            data=json.dumps({'password': 'wrongpassword'}),
            content_type='application/json'
        )
        assert response.status_code == 401

    def test_export_is_scoped_to_the_caller(self, authed_client, db_session, test_user):
        """Another account's fractals must never appear in this export."""
        from models import Goal, User

        other = User(username='otheruser', email='other@example.com')
        other.set_password('Password123')
        db_session.add(other)
        db_session.flush()

        other_root = Goal(
            name='Other private goal',
            owner_id=other.id,
        )
        db_session.add(other_root)
        db_session.flush()
        other_root.root_id = other_root.id
        db_session.commit()

        response = authed_client.post(
            '/api/auth/account/export',
            data=json.dumps({'password': 'Password123'}),
            content_type='application/json'
        )
        assert response.status_code == 200
        assert 'Other private goal' not in json.dumps(response.get_json())


@pytest.mark.integration
class TestAccountDeletionEndpoint:
    """Test account deletion endpoint."""
    
    def test_delete_account_schedules_erasure(self, authed_client, db_session, test_user):
        """
        Deletion schedules a real erasure after the published grace window.

        The account deliberately stays active and identifiable: the email is
        what lets the user cancel, and deactivating would lock them out of the
        cancellation endpoint itself. Anonymizing without deleting content is
        the behaviour this replaced.
        """
        payload = {
            'password': 'Password123',
            'confirmation': 'DELETE'
        }
        response = authed_client.delete(
            '/api/auth/account',
            data=json.dumps(payload),
            content_type='application/json'
        )
        assert response.status_code == 200
        body = response.get_json()
        assert body['grace_days'] == 30
        assert body['scheduled_deletion_at']

        from models import User
        db_session.expire_all()
        user = db_session.query(User).get(test_user.id)
        assert user.erasure_requested_at is not None
        # Still active, so the user can reach the cancellation endpoint.
        assert user.is_active is True
        # Still identifiable, so the cancellation email can reach them.
        assert user.username == 'testuser'

    def test_erasure_sweep_respects_the_grace_window(self, authed_client, db_session, test_user):
        """A pending request is only executed once the grace window elapses."""
        import datetime
        from models import User
        from services.user_service import UserService

        authed_client.delete(
            '/api/auth/account',
            data=json.dumps({'password': 'Password123', 'confirmation': 'DELETE'}),
            content_type='application/json'
        )
        user_id = test_user.id

        # Inside the window: nothing is deleted.
        result = UserService(db_session).execute_due_erasures()
        assert result['deleted_count'] == 0
        assert db_session.query(User).get(user_id) is not None

        # Past the window: the account is permanently gone.
        later = datetime.datetime.now(datetime.timezone.utc) + datetime.timedelta(days=31)
        result = UserService(db_session).execute_due_erasures(now=later)
        assert result['deleted_count'] == 1
        db_session.expire_all()
        assert db_session.query(User).get(user_id) is None

    def test_cancel_account_deletion(self, authed_client, db_session, test_user):
        """A user can reverse an erasure request during the grace window."""
        from models import User

        authed_client.delete(
            '/api/auth/account',
            data=json.dumps({'password': 'Password123', 'confirmation': 'DELETE'}),
            content_type='application/json'
        )

        response = authed_client.delete('/api/auth/account/deletion')
        assert response.status_code == 200

        db_session.expire_all()
        user = db_session.query(User).get(test_user.id)
        assert user.erasure_requested_at is None
        assert user.is_active is True

    
    def test_delete_account_wrong_password(self, authed_client):
        """Test account deletion with wrong password fails."""
        payload = {
            'password': 'wrongpassword',
            'confirmation': 'DELETE'
        }
        response = authed_client.delete(
            '/api/auth/account',
            data=json.dumps(payload),
            content_type='application/json'
        )
        assert response.status_code == 401
    
    def test_delete_account_wrong_confirmation(self, authed_client):
        """Test account deletion with wrong confirmation fails."""
        payload = {
            'password': 'Password123',
            'confirmation': 'delete'  # Should be uppercase DELETE
        }
        response = authed_client.delete(
            '/api/auth/account',
            data=json.dumps(payload),
            content_type='application/json'
        )
        # Should fail validation
        assert response.status_code == 400


@pytest.mark.integration
class TestTokenRefreshEndpoint:
    """Test token refresh endpoint."""
    
    def test_refresh_token_success(self, client, test_user):
        # Create an expired token within refresh window
        token = session_token_for(test_user, expires_delta=-timedelta(hours=1))
        
        response = client.post(
            '/api/auth/refresh',
            headers={'Authorization': f'Bearer {token}'}
        )
        assert response.status_code == 200
        data = json.loads(response.data)
        assert 'token' in data
        assert 'user' in data

    def test_cookie_refresh_requires_csrf(self, client, test_user):
        response = client.post(
            '/api/auth/login',
            data=json.dumps({
                'username_or_email': 'testuser',
                'password': 'Password123',
            }),
            content_type='application/json',
        )
        assert response.status_code == 200

        refresh_response = client.post('/api/auth/refresh')
        assert refresh_response.status_code == 403

    def test_cookie_refresh_accepts_matching_csrf(self, client, test_user):
        from config import config

        response = client.post(
            '/api/auth/login',
            data=json.dumps({
                'username_or_email': 'testuser',
                'password': 'Password123',
            }),
            content_type='application/json',
        )
        assert response.status_code == 200
        csrf_cookie = client.get_cookie(config.CSRF_COOKIE_NAME)

        refresh_response = client.post(
            '/api/auth/refresh',
            headers={config.CSRF_HEADER_NAME: csrf_cookie.value},
        )
        assert refresh_response.status_code == 200

    def test_remembered_cookie_refresh_preserves_persistent_cookie(self, client, test_user):
        from config import config

        response = client.post(
            '/api/auth/login',
            data=json.dumps({
                'username_or_email': 'testuser',
                'password': 'Password123',
                'remember_me': True,
            }),
            content_type='application/json',
        )
        assert response.status_code == 200
        csrf_cookie = client.get_cookie(config.CSRF_COOKIE_NAME)

        refresh_response = client.post(
            '/api/auth/refresh',
            headers={config.CSRF_HEADER_NAME: csrf_cookie.value},
        )

        assert refresh_response.status_code == 200
        data = json.loads(refresh_response.data)
        assert data['remember_me'] is True
        cookie_headers = refresh_response.headers.getlist('Set-Cookie')
        auth_cookie = next(header for header in cookie_headers if config.AUTH_COOKIE_NAME in header)
        csrf_cookie_header = next(header for header in cookie_headers if config.CSRF_COOKIE_NAME in header)
        assert 'Max-Age=' in auth_cookie
        assert 'Max-Age=' in csrf_cookie_header

    def test_refresh_token_past_window(self, client, test_user):
        # Token expired 8 days ago (window is 7 days)
        token = session_token_for(test_user, expires_delta=-timedelta(days=8))
        
        response = client.post(
            '/api/auth/refresh',
            headers={'Authorization': f'Bearer {token}'}
        )
        assert response.status_code == 401

    def test_refresh_token_invalid(self, client):
        """Test refresh with un-decodable garbage string."""
        response = client.post(
            '/api/auth/refresh',
            headers={'Authorization': 'Bearer garbage'}
        )
        assert response.status_code == 401


@pytest.mark.integration
class TestAccountLockout:
    """Test account lockout mechanism."""

    def test_account_lockout_after_five_failures(self, client, test_user):
        payload = {'username_or_email': 'testuser', 'password': 'wrongpassword'}
        # 5 failed attempts
        for _ in range(5):
            response = client.post('/api/auth/login', data=json.dumps(payload), content_type='application/json')
            assert response.status_code == 401
            
        # 6th attempt even with correct password should fail
        correct_payload = {'username_or_email': 'testuser', 'password': 'Password123'}
        response = client.post('/api/auth/login', data=json.dumps(correct_payload), content_type='application/json')
        assert response.status_code == 403
        data = json.loads(response.data)
        assert 'locked' in data['error'].lower()

    def test_account_lockout_recovers_after_15_minutes(self, client, db_session, test_user):
        from datetime import datetime, timedelta, timezone
        from models import User
        # Manually lock account from 16 minutes ago
        test_user.locked_until = datetime.now(timezone.utc) - timedelta(minutes=16)
        db_session.commit()
        
        # Should succeed now
        correct_payload = {'username_or_email': 'testuser', 'password': 'Password123'}
        response = client.post('/api/auth/login', data=json.dumps(correct_payload), content_type='application/json')
        assert response.status_code == 200


@pytest.mark.integration
class TestUsernameUpdateEndpoint:
    """Test username update endpoint."""

    def test_update_username_success(self, authed_client, db_session, test_user):
        payload = {
            'username': 'new_awesome_name',
            'password': 'Password123'
        }
        response = authed_client.put(
            '/api/auth/account/username',
            data=json.dumps(payload),
            content_type='application/json'
        )
        assert response.status_code == 200
        data = json.loads(response.data)
        assert data['username'] == 'new_awesome_name'
        
        db_session.expire_all()
        from models import User
        user = db_session.query(User).get(test_user.id)
        assert user.username == 'new_awesome_name'

    def test_update_username_conflict_fails(self, authed_client, db_session):
        # Create another user to conflict with
        from models import User
        other_user = User(
            username='takenname',
            email='taken2@example.com'
        )
        other_user.set_password('password')
        db_session.add(other_user)
        db_session.commit()
        
        payload = {
            'username': 'takenname',
            'password': 'Password123'
        }
        response = authed_client.put(
            '/api/auth/account/username',
            data=json.dumps(payload),
            content_type='application/json'
        )
        assert response.status_code == 400


@pytest.mark.integration
class TestForcePasswordChangeEnforcement:
    """Admin-forced password change must gate API access until resolved."""

    def _force_password_change(self, db_session, user):
        from sqlalchemy.orm.attributes import flag_modified
        from services.account_flags import FORCE_PASSWORD_CHANGE_PREFERENCE

        preferences = dict(user.preferences or {})
        preferences[FORCE_PASSWORD_CHANGE_PREFERENCE] = True
        user.preferences = preferences
        flag_modified(user, 'preferences')
        db_session.commit()

    def test_login_reports_must_change_password(self, client, db_session, test_user):
        self._force_password_change(db_session, test_user)

        response = client.post(
            '/api/auth/login',
            data=json.dumps({'username_or_email': 'testuser', 'password': 'Password123'}),
            content_type='application/json',
        )

        assert response.status_code == 200
        assert json.loads(response.data)['user']['must_change_password'] is True

    def test_gated_endpoint_returns_password_change_required(self, authed_client, db_session, test_user):
        self._force_password_change(db_session, test_user)

        response = authed_client.get('/api/auth/account/usage')

        assert response.status_code == 403
        data = json.loads(response.data)
        assert data['code'] == 'password_change_required'

    def test_me_endpoint_stays_accessible_with_flag(self, authed_client, db_session, test_user):
        self._force_password_change(db_session, test_user)

        response = authed_client.get('/api/auth/me')

        assert response.status_code == 200
        assert json.loads(response.data)['must_change_password'] is True

    def test_password_change_clears_flag_and_unblocks(self, authed_client, client, db_session, test_user):
        EmailService.clear_test_outbox()
        self._force_password_change(db_session, test_user)

        change_response = authed_client.put(
            '/api/auth/account/password',
            data=json.dumps({'current_password': 'Password123', 'new_password': 'Newpassword456'}),
            content_type='application/json',
        )
        assert change_response.status_code == 200
        replacement_headers = {'Authorization': f"Bearer {json.loads(change_response.data)['token']}"}

        unblocked_response = client.get('/api/auth/account/usage', headers=replacement_headers)
        assert unblocked_response.status_code == 200

        me_response = client.get('/api/auth/me', headers=replacement_headers)
        assert json.loads(me_response.data)['must_change_password'] is False

        notices = [email for email in TEST_EMAIL_OUTBOX if email['template_key'] == 'password_changed_notice']
        assert len(notices) == 1
        assert notices[0]['to'] == test_user.email

    def test_password_reset_clears_flag(self, client, db_session, test_user):
        EmailService.clear_test_outbox()
        self._force_password_change(db_session, test_user)

        client.post(
            '/api/auth/password/forgot',
            data=json.dumps({'email': test_user.email}),
            content_type='application/json',
        )
        reset_url = TEST_EMAIL_OUTBOX[0]['text'].splitlines()[3]
        raw_token = parse_qs(urlparse(reset_url).query)['token'][0]

        reset_response = client.post(
            '/api/auth/password/reset',
            data=json.dumps({'token': raw_token, 'new_password': 'Newpassword456'}),
            content_type='application/json',
        )
        assert reset_response.status_code == 200

        db_session.expire_all()
        from services.account_flags import must_change_password
        from models import User
        refreshed = db_session.get(User, test_user.id)
        assert must_change_password(refreshed) is False

        notices = [email for email in TEST_EMAIL_OUTBOX if email['template_key'] == 'password_changed_notice']
        assert len(notices) == 1
        assert notices[0]['to'] == test_user.email


@pytest.mark.integration
class TestSecurityNoticeEmails:
    def test_email_change_notifies_old_address(self, authed_client, test_user):
        EmailService.clear_test_outbox()
        old_email = test_user.email

        response = authed_client.put(
            '/api/auth/account/email',
            data=json.dumps({'email': 'brand-new@example.com', 'password': 'Password123'}),
            content_type='application/json',
        )
        assert response.status_code == 200

        notices = [email for email in TEST_EMAIL_OUTBOX if email['template_key'] == 'email_changed_notice']
        assert len(notices) == 1
        assert notices[0]['to'] == old_email
        assert 'brand-new@example.com' in notices[0]['text']
