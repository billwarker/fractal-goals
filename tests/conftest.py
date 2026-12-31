"""
Pytest configuration and shared fixtures for Fractal Goals tests.

This file contains:
- Database fixtures for creating test databases
- Sample data fixtures for common test scenarios
- Configuration for pytest plugins
"""

import os
import sys
import pytest
from sqlalchemy import MetaData, event, text
from datetime import datetime, timedelta, timezone
import uuid
import json

# Add parent directory to path so we can import app modules
sys.path.insert(0, os.path.abspath(os.path.join(os.path.dirname(__file__), '..')))

from tests.test_env import bootstrap_test_environment

bootstrap_test_environment()

from flask import Flask
from flask_cors import CORS
import models
from models import (
    Base, Goal, PracticeSession,
    ActivityGroup, ActivityDefinition, MetricDefinition, SplitDefinition,
    ActivityInstance, MetricValue, SessionTemplate,
    init_db, get_session
)

# Import blueprints
from blueprints.activities_api import activities_bp
from blueprints.sessions_api import sessions_bp
from blueprints.goals_api import goals_bp
from blueprints.templates_api import templates_bp
from blueprints.timers_api import timers_bp
from blueprints.programs_api import programs_bp
from blueprints.calendar_periods_api import calendar_periods_bp
from blueprints.program_session_plans_api import program_session_plans_bp
from blueprints.notes_api import notes_bp
from blueprints.storage_api import storage_bp
from blueprints.note_filters_api import note_filters_bp
from blueprints.dashboards_api import dashboards_bp
from blueprints.page_surface_api import page_surface_bp
from blueprints.analytics_api import analytics_bp
from blueprints.logs_api import logs_api
from blueprints.auth_api import auth_bp
from blueprints.device_auth_api import device_auth_bp
from blueprints.billing_api import billing_bp
from blueprints.reminders_api import reminders_bp
from blueprints.sync_api import sync_bp
from blueprints.client_version import register_client_version
from blueprints.admin_api import admin_bp
from blueprints.goal_levels_api import goal_levels_bp
from blueprints.public_api import public_bp
from blueprints.health_api import health_bp
from blueprints.telemetry_api import telemetry_bp
from blueprints.circuits_api import circuits_bp
from blueprints.agent_api import agent_bp, agent_internal_bp, agent_metadata_bp, agent_oauth_bp
from services.completion_handlers import clear_achievement_context, clear_live_progress


def session_token_for(user, *, expires_delta=None, **kwargs):
    """Mint a real session token; ``expires_delta`` shifts its expiry from now."""
    from config import config
    from services.auth_service import AuthService

    if expires_delta is not None:
        kwargs['issued_at'] = (
            datetime.now(timezone.utc)
            + expires_delta
            - timedelta(hours=config.JWT_EXPIRATION_HOURS)
        )
    return AuthService.issue_token(user, **kwargs)


def session_headers_for(user):
    return {
        'Authorization': f'Bearer {session_token_for(user)}',
        'Content-Type': 'application/json',
    }


TEST_PROXY_HOPS = 3
TEST_PROXY_SECRET = 'test-proxy-secret-that-is-at-least-32-chars'


@pytest.fixture(scope='session')
def test_database_engine():
    """Build the schema once; individual tests still use real transactions."""
    from config import config
    from sqlalchemy import create_engine
    from sqlalchemy.engine import make_url

    database_url = config.get_database_url()
    database_name = make_url(database_url).database or ''
    if config.ENV != 'testing' or 'test' not in database_name.lower():
        pytest.fail('Refusing to reset a database without a test database name in ENV=testing')

    engine = create_engine(database_url, echo=False)
    try:
        with engine.begin() as connection:
            connection.execute(text('DROP TABLE IF EXISTS visualization_annotations CASCADE'))
            connection.execute(text('DROP TABLE IF EXISTS activity_instance_modes CASCADE'))
        # Drop what the database actually holds, so a schema built by another branch resets cleanly.
        # alembic_version stays: the backup/restore drill reads the test database's revision stamp.
        existing = MetaData()
        existing.reflect(engine, only=lambda name, _metadata: name != 'alembic_version')
        existing.drop_all(engine)
        init_db(engine)
        yield engine
    finally:
        engine.dispose()


@pytest.fixture(scope='function')
def app(test_database_engine, test_database_reset_sql, monkeypatch):
    """Create and configure a test Flask application instance."""
    
    # Create Flask app for testing
    test_app = Flask(__name__)
    test_app.config['TESTING'] = True
    
    # Load configuration to get DATABASE_URL
    from config import config
    test_app.config['MAX_CONTENT_LENGTH'] = config.MAX_CONTENT_LENGTH
    # Mirror production: forwarded headers are trusted only from the attested proxy.
    from request_identity import configure_request_identity
    configure_request_identity(test_app, hops=TEST_PROXY_HOPS, secret=TEST_PROXY_SECRET)
    
    # Enable CORS
    CORS(test_app, resources={
        r"/api/*": {
            "origins": "*",
            "methods": ["GET", "POST", "PUT", "PATCH", "DELETE"],
            "allow_headers": ["Content-Type", config.CSRF_HEADER_NAME],
            "expose_headers": [config.CSRF_HEADER_NAME],
        }
    })
    
    # Register blueprints
    test_app.register_blueprint(activities_bp)
    test_app.register_blueprint(sessions_bp)
    test_app.register_blueprint(goals_bp)
    test_app.register_blueprint(templates_bp)
    test_app.register_blueprint(timers_bp)
    test_app.register_blueprint(programs_bp)
    test_app.register_blueprint(program_session_plans_bp)
    test_app.register_blueprint(calendar_periods_bp)
    test_app.register_blueprint(notes_bp)
    test_app.register_blueprint(storage_bp)
    test_app.register_blueprint(note_filters_bp)
    test_app.register_blueprint(dashboards_bp)
    test_app.register_blueprint(page_surface_bp)
    test_app.register_blueprint(analytics_bp)
    test_app.register_blueprint(logs_api)
    test_app.register_blueprint(auth_bp)
    test_app.register_blueprint(device_auth_bp)
    test_app.register_blueprint(sync_bp)
    test_app.register_blueprint(reminders_bp)
    test_app.register_blueprint(billing_bp)
    register_client_version(test_app)
    test_app.register_blueprint(admin_bp)
    test_app.register_blueprint(goal_levels_bp)
    test_app.register_blueprint(public_bp)
    test_app.register_blueprint(health_bp)
    test_app.register_blueprint(telemetry_bp)
    test_app.register_blueprint(circuits_bp)
    test_app.register_blueprint(agent_bp)
    test_app.register_blueprint(agent_internal_bp)
    test_app.register_blueprint(agent_oauth_bp)
    test_app.register_blueprint(agent_metadata_bp)

    from blueprints.error_handlers import register_error_handlers
    register_error_handlers(test_app)
    from blueprints.goal_changes import register_goal_changes
    register_goal_changes(test_app)

    from contracts.checking import install_contract_checks
    install_contract_checks(test_app)

    # Initialize Limiter
    from extensions import limiter
    limiter.init_app(test_app)
    
    @test_app.teardown_appcontext
    def shutdown_session(exception=None):
        from models import remove_session
        remove_session()

    @test_app.before_request
    def reset_request_scoped_contexts():
        clear_achievement_context()
        clear_live_progress()

    @test_app.teardown_request
    def clear_request_scoped_contexts(exception=None):
        clear_achievement_context()
        clear_live_progress()
    
    # Reset rows in one transaction without replacing table/index storage on
    # disk. Keep real commits and independent connections for lock tests.
    import models.base as model_base

    model_base.remove_session()
    monkeypatch.setattr(model_base, '_session_factory', None)
    monkeypatch.setattr(model_base, 'get_engine', lambda db_url=None: test_database_engine)
    monkeypatch.setattr(models, 'get_engine', lambda db_url=None: test_database_engine)
    with test_database_engine.begin() as connection:
        connection.execute(text("SET LOCAL lock_timeout = '5s'"))
        connection.exec_driver_sql(test_database_reset_sql)

    try:
        yield test_app
    finally:
        model_base.remove_session()


@pytest.fixture(scope='session')
def test_database_reset_sql(test_database_engine):
    """Delete children first; reset any serial/identity sequences as well."""
    from sqlalchemy import inspect

    preparer = test_database_engine.dialect.identifier_preparer
    statements = [
        f'DELETE FROM {preparer.format_table(table)}'
        for table in reversed(Base.metadata.sorted_tables)
    ]
    statements.extend(
        f'ALTER SEQUENCE {preparer.quote(name)} RESTART'
        for name in inspect(test_database_engine).get_sequence_names()
    )
    return '; '.join(statements)


@pytest.fixture(scope='function')
def client(app):
    """Create a test client for the Flask application."""
    return app.test_client()


@pytest.fixture(scope='function')
def runner(app):
    """Create a test CLI runner for the Flask application."""
    return app.test_cli_runner()


@pytest.fixture(scope='function')
def db_session(app):
    """Create a database session for tests."""
    # Use models.get_engine() which is patched by the app fixture
    engine = models.get_engine()
    session = get_session(engine)
    yield session
    session.close()


@pytest.fixture(scope='function')
def query_counter(app):
    """Count SQL statements executed during a test block."""
    engine = models.get_engine()
    counts = {"total": 0}

    def _before_cursor_execute(conn, cursor, statement, parameters, context, executemany):
        counts["total"] += 1

    event.listen(engine, "before_cursor_execute", _before_cursor_execute)
    try:
        yield counts
    finally:
        event.remove(engine, "before_cursor_execute", _before_cursor_execute)


@pytest.fixture(scope='function')
def test_user(db_session):
    """Create a test user."""
    from config import config
    from models import User
    
    user = User(
        id=str(uuid.uuid4()),
        username="testuser",
        email="test@example.com",
        terms_accepted_version=config.TERMS_VERSION,
        terms_accepted_at=datetime.now(timezone.utc),
        privacy_accepted_version=config.PRIVACY_VERSION,
        privacy_accepted_at=datetime.now(timezone.utc),
    )
    user.set_password("Password123")
    db_session.add(user)
    db_session.commit()
    return user

@pytest.fixture(scope='function')
def auth_headers(client, test_user):
    """Return auth headers for the test user."""
    return session_headers_for(test_user)


@pytest.fixture(scope='function')
def authed_client(client, auth_headers):
    """Client that automatically sends auth headers."""
    class AuthedClient:
        def __init__(self, client, headers):
            self.client = client
            self.headers = headers
            
        def get(self, *args, **kwargs):
            return self.client.get(*args, headers=self.headers, **kwargs)
            
        def post(self, *args, **kwargs):
            return self.client.post(*args, headers=self.headers, **kwargs)
            
        def put(self, *args, **kwargs):
            return self.client.put(*args, headers=self.headers, **kwargs)
            
        def patch(self, *args, **kwargs):
            return self.client.patch(*args, headers=self.headers, **kwargs)
            
        def delete(self, *args, **kwargs):
            return self.client.delete(*args, headers=self.headers, **kwargs)
            
    return AuthedClient(client, auth_headers)

# Sample Data Fixtures
# ============================================================================

@pytest.fixture
def sample_ultimate_goal(db_session, test_user):
    """Create a sample UltimateGoal for testing."""
    goal = Goal(
        id=str(uuid.uuid4()),
        name="Master Software Engineering",
        description="Become a world-class software engineer",
        created_at=datetime.now(timezone.utc),
        owner_id=test_user.id,
        root_id=None  # Will be set to self
    )
    goal.root_id = goal.id
    db_session.add(goal)
    db_session.commit()
    return goal


@pytest.fixture
def sample_goal_hierarchy(db_session, sample_ultimate_goal):
    """Create a complete goal hierarchy for testing."""
    
    # Long-term goal
    long_term = Goal(
        id=str(uuid.uuid4()),
        name="Master Backend Development",
        description="Become expert in backend systems",
        parent_id=sample_ultimate_goal.id,
        root_id=sample_ultimate_goal.id,
        created_at=datetime.now(timezone.utc)
    )
    db_session.add(long_term)
    
    # Mid-term goal
    mid_term = Goal(
        id=str(uuid.uuid4()),
        name="Learn Python Advanced Concepts",
        description="Master decorators, metaclasses, async",
        parent_id=long_term.id,
        root_id=sample_ultimate_goal.id,
        created_at=datetime.now(timezone.utc)
    )
    db_session.add(mid_term)
    
    # Short-term goal
    short_term = Goal(
        id=str(uuid.uuid4()),
        name="Complete Python Testing Course",
        description="Learn pytest and testing best practices",
        parent_id=mid_term.id,
        root_id=sample_ultimate_goal.id,
        deadline=datetime.now(timezone.utc) + timedelta(days=30),
        created_at=datetime.now(timezone.utc)
    )
    db_session.add(short_term)
    
    db_session.commit()
    
    return {
        'ultimate': sample_ultimate_goal,
        'long_term': long_term,
        'mid_term': mid_term,
        'short_term': short_term
    }


@pytest.fixture
def sample_activity_group(db_session, sample_ultimate_goal):
    """Create a sample ActivityGroup for testing."""
    group = ActivityGroup(
        id=str(uuid.uuid4()),
        root_id=sample_ultimate_goal.id,
        name="Strength Training",
        description="Resistance exercises",
        created_at=datetime.now(timezone.utc),
        sort_order=1
    )
    db_session.add(group)
    db_session.commit()
    return group


@pytest.fixture
def sample_activity_definition(db_session, sample_ultimate_goal, sample_activity_group):
    """Create a sample ActivityDefinition with metrics for testing."""
    activity = ActivityDefinition(
        id=str(uuid.uuid4()),
        root_id=sample_ultimate_goal.id,
        name="Bench Press",
        description="Barbell bench press",
        has_sets=True,
        has_metrics=True,
        metrics_multiplicative=False,
        has_splits=False,
        group_id=sample_activity_group.id,
        created_at=datetime.now(timezone.utc)
    )
    db_session.add(activity)
    db_session.commit()
    
    # Add metrics
    weight_metric = MetricDefinition(
        id=str(uuid.uuid4()),
        activity_id=activity.id,
        root_id=sample_ultimate_goal.id,
        name="Weight",
        unit="lbs",
        is_best_set_metric=True,
        is_multiplicative=False,
        is_active=True,
        created_at=datetime.now(timezone.utc)
    )
    reps_metric = MetricDefinition(
        id=str(uuid.uuid4()),
        activity_id=activity.id,
        root_id=sample_ultimate_goal.id,
        name="Reps",
        unit="reps",
        is_best_set_metric=False,
        is_multiplicative=False,
        is_active=True,
        created_at=datetime.now(timezone.utc)
    )
    db_session.add(weight_metric)
    db_session.add(reps_metric)
    db_session.commit()
    
    return activity


@pytest.fixture
def sample_practice_session(db_session, sample_goal_hierarchy):
    """Create a sample PracticeSession for testing."""
    session = PracticeSession(
        id=str(uuid.uuid4()),
        owner_id=sample_goal_hierarchy['ultimate'].owner_id,
        name="Morning Workout",
        description="Strength training session",
        root_id=sample_goal_hierarchy['ultimate'].id,
        session_start=datetime.now(timezone.utc),
        created_at=datetime.now(timezone.utc),
        attributes=json.dumps({})
    )
    db_session.add(session)
    db_session.commit()
    return session


@pytest.fixture
def sample_activity_instance(db_session, sample_practice_session, sample_activity_definition):
    """Create a sample ActivityInstance for testing."""
    instance = ActivityInstance(
        id=str(uuid.uuid4()),
        session_id=sample_practice_session.id,
        activity_definition_id=sample_activity_definition.id,
        root_id=sample_practice_session.root_id,
        created_at=datetime.now(timezone.utc),
        time_start=None,
        time_stop=None,
        duration_seconds=None,
        data=json.dumps({})
    )
    db_session.add(instance)
    db_session.commit()
    return instance


@pytest.fixture
def sample_session_template(db_session, sample_ultimate_goal):
    """Create a sample SessionTemplate for testing."""
    template = SessionTemplate(
        id=str(uuid.uuid4()),
        name="Full Body Workout",
        description="Complete full body training session",
        root_id=sample_ultimate_goal.id,
        created_at=datetime.now(timezone.utc),
        template_data=json.dumps({
            'sections': [
                {
                    'name': 'Warm-up',
                    'exercises': []
                },
                {
                    'name': 'Main Work',
                    'exercises': []
                }
            ]
        })
    )
    db_session.add(template)
    db_session.commit()
    return template


# ============================================================================
# Helper Functions
# ============================================================================

def create_goal(db_session, goal_type, name, parent=None, root=None):
    """Helper function to create a goal of any type."""
    
    goal = Goal(
        id=str(uuid.uuid4()),
        name=name,
        description=goal_type, # just store type as a string for now
        parent_id=parent.id if parent else None,
        root_id=root.id if root else None,
        created_at=datetime.now(timezone.utc)
    )
    
    # If this is an UltimateGoal, set root_id to self
    if goal_type == 'UltimateGoal':
        goal.root_id = goal.id
    
    db_session.add(goal)
    db_session.commit()
    return goal
