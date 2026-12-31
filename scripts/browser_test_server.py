"""Serve the real Flask app and built client against a disposable local database."""

from pathlib import Path
import os
import subprocess
import sys
import uuid

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
os.environ["ENV"] = "testing"
os.environ["FLASK_DEBUG"] = "false"
os.environ["SENTRY_DSN"] = ""
# libpq's Kerberos lookup crashes forked workers on macOS.
os.environ["PGGSSENCMODE"] = "disable"
os.environ["RATELIMIT_ENABLED"] = "false"
# Gunicorn serves the parallel browsers from BROWSER_SERVER_WORKERS processes (see serve());
# each gets its own pool, sized so all of them stay well under PostgreSQL's 100 connections.
os.environ.setdefault("DB_POOL_SIZE", "8")
os.environ.setdefault("DB_MAX_OVERFLOW", "8")
os.environ["AGENT_MCP_RESOURCE_URI"] = "https://mcp.browser.invalid/mcp"
os.environ["AGENT_OAUTH_ISSUER"] = "https://issuer.browser.invalid"
os.environ["AGENT_ADAPTER_ID"] = "browser-test-adapter"
os.environ["AGENT_ADAPTER_SHARED_SECRET"] = "browser-test-only-shared-secret"
# Lets the Ask AI pop-up list seeded conversations; no provider keys exist, so nothing calls out.
os.environ["AGENT_EMBEDDED_PRIVACY_APPROVED"] = "true"

from config import config
from sqlalchemy import create_engine, text
from scripts.browser_large_seed import seed_large
from scripts.browser_showcase_seed import seed_showcase
from sqlalchemy.engine import make_url


def _seed_planning_fractal(db, suffix, user, level, today):
    """A separate fractal whose weekly program day uses a set-based template, for plan workflows.

    It has no active session, so browser specs can start a planned session there. Models are
    imported here because they must load after the isolated database URL is configured.
    """
    from datetime import datetime, timedelta
    from models import (
        ActivityDefinition,
        Goal,
        MetricDefinition,
        Program,
        ProgramBlock,
        ProgramDay,
        ProgramDayTemplate,
        SessionTemplate,
        program_goals,
    )

    root_id = f"browser-plan-root-{suffix}"
    db.add(Goal(id=root_id, root_id=root_id, owner_id=user.id, level_id=level.id, name=f"Browser Planning {suffix}"))
    db.flush()
    db.add(ActivityDefinition(
        id=f"browser-plan-bench-{suffix}", root_id=root_id, name="Bench Press", has_sets=True, has_metrics=True,
    ))
    db.flush()
    db.add(MetricDefinition(
        id=f"browser-plan-weight-{suffix}", activity_id=f"browser-plan-bench-{suffix}", root_id=root_id,
        name="Weight", unit="kg",
    ))
    db.add(ActivityDefinition(
        id=f"browser-plan-row-{suffix}", root_id=root_id, name="Barbell Row", has_sets=True, has_metrics=True,
    ))
    db.flush()
    db.add(MetricDefinition(
        id=f"browser-plan-row-weight-{suffix}", activity_id=f"browser-plan-row-{suffix}", root_id=root_id,
        name="Weight", unit="kg",
    ))
    db.add(SessionTemplate(
        id=f"browser-plan-template-{suffix}", root_id=root_id, name="Bench Day",
        template_data={"sections": [{"name": "Main", "items": [{
            "type": "activity", "activity_definition_id": f"browser-plan-bench-{suffix}",
            "name": "Bench Press", "item_key": "bench",
        }, {
            "type": "activity", "activity_definition_id": f"browser-plan-row-{suffix}",
            "name": "Barbell Row", "item_key": "row",
        }]}]},
    ))
    db.add(Program(
        id=f"browser-plan-program-{suffix}", root_id=root_id, name=f"Strength {suffix}",
        start_date=datetime.combine(today - timedelta(days=7), datetime.min.time()),
        end_date=datetime.combine(today + timedelta(days=21), datetime.max.time()),
        weekly_schedule={},
    ))
    db.add(ProgramBlock(
        id=f"browser-plan-block-{suffix}", program_id=f"browser-plan-program-{suffix}", name="Block 1",
        start_date=today - timedelta(days=7), end_date=today + timedelta(days=21),
    ))
    db.flush()
    # The program's goals bound block focus; Block 1 starts unfocused, as legacy blocks do.
    db.execute(program_goals.insert().values(program_id=f"browser-plan-program-{suffix}", goal_id=root_id))
    db.add(ProgramDay(
        id=f"browser-plan-day-{suffix}", program_id=f"browser-plan-program-{suffix}", name="Upper A",
        day_of_week=[today.strftime("%A")],
    ))
    db.flush()
    db.add(ProgramDayTemplate(
        program_day_id=f"browser-plan-day-{suffix}", session_template_id=f"browser-plan-template-{suffix}",
        is_required=True, order=0,
    ))


def _publish_demo_examples(db, now):
    """Publish the showcase plus a second, smaller example: the landing's live demo tours both."""
    from models import Goal
    from scripts.browser_showcase_seed import SHOWCASE_ROOT_ID
    from services.landing_publish_service import LandingPublishService

    second = "demo-spanish-root"
    db.add(Goal(id=second, root_id=second, owner_id="sweep-admin", level_id="browser-ultimate-level",
                name="Hold a conversation in Spanish", created_at=now))
    db.flush()
    for index, name in enumerate(("Learn the 1,000 most common words", "Speak for ten minutes a day")):
        db.add(Goal(id=f"demo-spanish-goal-{index}", root_id=second, parent_id=second, owner_id="sweep-admin",
                    name=name, sort_order=index, created_at=now))
    db.flush()
    service = LandingPublishService(db)
    _, error, _ = service.update_landing_example_settings({"examples": [
        {"root_id": SHOWCASE_ROOT_ID, "label": "Jazz guitar", "sort_order": 0},
        {"root_id": second, "label": "Spanish", "sort_order": 1},
    ]})
    if error:
        raise RuntimeError(f"Could not save the demo examples: {error}")
    _, error, _ = service.publish_landing_examples()
    if error:
        raise RuntimeError(f"Could not publish the demo examples: {error}")


def _seed_embedded_proposal(db, suffix, user):
    """An Ask AI conversation whose last turn left a create-goal proposal awaiting review.

    The proposal is built by the same task/proposal services the embedded worker uses, so the
    preview, hash, and approval path are real; only the provider call that would have produced
    it is skipped.
    """
    from datetime import datetime, timezone
    from models import (
        AgentEmbeddedConversation, AgentEmbeddedMessage, AgentEmbeddedRun, Goal, GoalLevel,
    )
    from services.agent_harness_service import AgentHarnessService

    root_id = f"browser-ai-root-{suffix}"
    db.add(GoalLevel(id=f"browser-ai-long-level-{suffix}", name='Long Term Goal', rank=1,
                     color='#ff9800', owner_id=user.id, root_id=root_id))
    db.flush()
    request = "Add a long-term goal for weekly mobility work."
    conversation = AgentEmbeddedConversation(user_id=user.id, root_id=root_id, provider="openai",
                                             model="browser-seeded", timezone="UTC")
    db.add(conversation)
    db.flush()
    user_message = AgentEmbeddedMessage(conversation_id=conversation.id, role="user", content=request)
    db.add(user_message)
    db.flush()
    harness = AgentHarnessService(db)
    task = harness.create_task(user.id, {
        "root_id": root_id, "request_text": request, "timezone": "UTC", "context": {},
    }, execution_origin="embedded_openai", commit=False)
    proposal = harness.create_proposal(user.id, task["id"], {"operations": [{
        "operation_id": "mobility-goal",
        "type": "create_goal",
        "data": {"name": f"Weekly mobility {suffix}", "type": "LongTermGoal", "parent_id": root_id},
    }]}, commit=False)
    db.add(AgentEmbeddedMessage(conversation_id=conversation.id, role="assistant",
                                content="I prepared one change for you to review."))
    db.add(AgentEmbeddedRun(
        conversation_id=conversation.id, user_id=user.id, root_id=root_id, status="succeeded",
        step_budget=8, token_budget=20000, checkpoint={"user_message_id": user_message.id},
        proposal_id=proposal["id"], finished_at=datetime.now(timezone.utc),
    ))


def _seed_goal_heatmap(db, suffix, user, now):
    """A multi-year goal with timed, untimed and milestone evidence for browser checks."""
    from datetime import timedelta
    from models import Goal, GoalCompletionCondition, GoalLevel, Session, ActivityDefinition, ActivityInstance, EventLog, activity_goal_associations

    root_id = f"browser-root-{suffix}"
    goal_id = f"browser-heatmap-goal-{suffix}"
    level_id = f"browser-long-level-{suffix}"
    db.add(GoalLevel(id=level_id, name='Long Term Goal', rank=1, color='#ff9800', owner_id=user.id, root_id=root_id))
    db.flush()
    db.add(Goal(id=goal_id, root_id=root_id, parent_id=root_id, owner_id=user.id, level_id=level_id,
                name=f'Heatmap Guitar {suffix}', created_at=now - timedelta(days=500),
                description='Build a steady guitar practice habit.'))
    db.add(ActivityDefinition(id=f'browser-heatmap-activity-{suffix}', root_id=root_id,
                              name='Guitar practice', has_metrics=False, has_sets=False))
    db.flush()
    db.execute(activity_goal_associations.insert().values(goal_id=goal_id, activity_id=f'browser-heatmap-activity-{suffix}'))
    # Isolate these completed sessions from the active-session production workflow.
    for index, days_ago in enumerate([400, 40, 2, 1]):
        occurred = now - timedelta(days=days_ago)
        session_id = f'browser-heatmap-session-{suffix}-{index}'
        db.add(Session(id=session_id, root_id=root_id, owner_id=user.id, name='Guitar session',
                       session_start=occurred, completed=True, completed_at=occurred))
        db.flush()
        db.add(ActivityInstance(id=f'browser-heatmap-instance-{suffix}-{index}', root_id=root_id,
            session_id=session_id, activity_definition_id=f'browser-heatmap-activity-{suffix}',
            completed=True, created_at=occurred, time_start=occurred, time_stop=occurred,
            duration_seconds=None if index == 3 else 1800, data={}))
    db.add(GoalCompletionCondition(id=f'browser-heatmap-condition-{suffix}', root_id=root_id, goal_id=goal_id,
                                   activity_definition_id=f'browser-heatmap-activity-{suffix}',
                                   kind='consistency', measure='sets', required_count=20))
    db.query(Goal).filter(Goal.id == goal_id).update({'completion_condition': 'activity_threshold'})
    # A completed milestone child so the heatmap shows a milestone day.
    db.add(Goal(id=f'browser-heatmap-milestone-{suffix}', root_id=root_id, parent_id=goal_id, owner_id=user.id,
                level_id=level_id, name='First clean performance', created_at=now - timedelta(days=40),
                started_at=now - timedelta(days=40), completed=True, completed_at=now - timedelta(days=2),
                completion_source='manual'))
    # The add-chart workflow mutates its own goal so it never changes the chart count the
    # saved-view workflow asserts on Heatmap Guitar while both run in parallel.
    db.add(Goal(id=f'browser-chart-sandbox-{suffix}', root_id=root_id, parent_id=root_id, owner_id=user.id,
                level_id=level_id, name=f'Chart Sandbox {suffix}', created_at=now - timedelta(days=30)))
    # Goals set from a Guitar practice chart go under this one, for the same reason: the heatmap
    # workflow asserts Heatmap Guitar's exact timeline count.
    db.add(Goal(id=f'browser-chart-parent-{suffix}', root_id=root_id, parent_id=root_id, owner_id=user.id,
                level_id=level_id, name=f'Chart Parent {suffix}', created_at=now - timedelta(days=30)))
    db.flush()
    db.execute(activity_goal_associations.insert().values(goal_id=f'browser-chart-parent-{suffix}', activity_id=f'browser-heatmap-activity-{suffix}'))
    for index in range(25):
        db.add(EventLog(id=f'browser-heatmap-event-{suffix}-{index}', root_id=root_id,
            event_type='activity.associated', entity_type='activity_definition', entity_id=f'archived-{index}',
            timestamp=now - timedelta(days=40),
            payload={'goal_id': goal_id, 'activity_name': f'Practice plan {index}'}))


def _seed_time_split(db, suffix, user, ultimate_level, now):
    """Two sibling goals with timed practice and a one-off link (e2e/inheritance-and-time-split.spec.js)."""
    from datetime import timedelta
    from models import (
        ActivityDefinition, ActivityInstance, Goal, GoalLevel, Session, activity_goal_associations,
        activity_instance_goal_associations,
    )

    root_id = f"browser-time-split-root-{suffix}"
    level_id = f"browser-time-split-level-{suffix}"
    db.add(Goal(id=root_id, root_id=root_id, owner_id=user.id, level_id=ultimate_level.id, name=f"Browser Time Split {suffix}",
                created_at=now - timedelta(days=60)))
    db.flush()
    db.add(GoalLevel(id=level_id, name='Long Term Goal', rank=1, color='#ff9800', owner_id=user.id, root_id=root_id))
    db.flush()
    goals = {key: f"browser-time-split-{key}-{suffix}" for key in ("lever", "press", "singles")}
    for key, name, parent in (("lever", "Front Lever", root_id), ("press", "Handstand Press", root_id),
                              ("singles", "Press Singles", goals["press"])):
        db.add(Goal(id=goals[key], root_id=root_id, parent_id=parent, owner_id=user.id, level_id=level_id, name=name,
                    created_at=now - timedelta(days=60)))
    db.flush()
    for key, goal_key in (("holds", "lever"), ("presses", "press"), ("walks", None)):
        activity_id = f"browser-time-split-{key}-{suffix}"
        db.add(ActivityDefinition(id=activity_id, root_id=root_id, name=key.capitalize(), has_metrics=False, has_sets=False))
        db.flush()
        if goal_key:
            db.execute(activity_goal_associations.insert().values(goal_id=goals[goal_key], activity_id=activity_id))
    # Over a day before the run, items included, so the edge details read "Last activity yesterday".
    occurred = now - timedelta(days=1, hours=2)
    session_id = f"browser-time-split-session-{suffix}"
    db.add(Session(id=session_id, root_id=root_id, owner_id=user.id, name='Upper body', session_start=occurred,
                   completed=True, completed_at=occurred))
    db.flush()
    # Front Lever 45 minutes, Handstand Press 15: a 75% / 25% split under the root.
    for key, minutes in (("holds", 45), ("presses", 15), ("walks", 5)):
        db.add(ActivityInstance(id=f"browser-time-split-instance-{key}-{suffix}", root_id=root_id, session_id=session_id,
                                activity_definition_id=f"browser-time-split-{key}-{suffix}", completed=True,
                                created_at=occurred, time_start=occurred, time_stop=occurred + timedelta(minutes=minutes),
                                duration_seconds=minutes * 60, data={}))
    db.flush()
    # Walks are linked one-off to Press Singles, so they show under "Logged one-off" there and above.
    db.execute(activity_instance_goal_associations.insert().values(
        activity_instance_id=f"browser-time-split-instance-walks-{suffix}", goal_id=goals["singles"]))


def _seed_performance_fractal(db, suffix, user, ultimate_level, now):
    """Large list/tree fixtures kept separate from workflow-mutated browser roots."""
    from datetime import timedelta
    from models import Goal, Session
    root_id = f'browser-performance-{suffix}'
    db.add(Goal(id=root_id, root_id=root_id, owner_id=user.id, level_id=ultimate_level.id,
                name=f'Browser Performance {suffix}'))
    db.flush()
    db.add_all([Goal(id=f'{root_id}-goal-{index}', root_id=root_id, owner_id=user.id,
                    parent_id=root_id, level_id=ultimate_level.id, name=f'Performance goal {index}')
                for index in range(150)])
    db.execute(Session.__table__.insert(), [dict(id=f'{root_id}-session-{index}', root_id=root_id,
        owner_id=user.id, name=f'Performance session {index}', session_start=now - timedelta(days=index + 1),
        session_end=now - timedelta(days=index + 1) + timedelta(minutes=30), completed=True,
        total_duration_seconds=1800, attributes={'private_notes': 'large body ' * 4000}) for index in range(120)])


def serve(app):
    """Serve the seeded app with several Gunicorn worker processes.

    Parallel test browsers (two workflow workers, four sweep workers) each fire bursts of
    requests; one threaded dev-server process serialises them on the GIL and stalls first
    loads. The app is preloaded, so the setup above (seeded database, limiter off) is inherited
    by every worker; each drops the inherited database connections after forking.
    """
    from gunicorn.app.base import BaseApplication

    import models
    import models.base

    # Fork with no open sessions or pooled connections: a connection (or a transaction left
    # open by the seeding session) shared across processes hangs requests.
    models.remove_session()
    if models.base._cached_engine is not None:
        models.base._cached_engine.dispose()

    def post_fork(_server, _worker):
        if models.base._cached_engine is not None:
            models.base._cached_engine.dispose(close=False)

    class BrowserFixtureServer(BaseApplication):
        def load_config(self):
            for key, value in {
                # BROWSER_SERVER_PORT runs a second server beside the default (a parity capture while a sweep runs).
                "bind": f"127.0.0.1:{os.environ.get('BROWSER_SERVER_PORT', '8012')}",
                "workers": int(os.environ.get("BROWSER_SERVER_WORKERS", "3")),
                "threads": 4,
                "preload_app": True,
                "timeout": 120,
                "graceful_timeout": 5,
                # Longer than a test's pause between API calls, so a reused connection isn't
                # closed under it (the 2 s default caused ECONNRESET in Playwright requests).
                "keepalive": 75,
                "post_fork": post_fork,
                "accesslog": None,
                "loglevel": "warning",
            }.items():
                self.cfg.set(key, value)

        def load(self):
            return app

    BrowserFixtureServer().run()


def main():
    owner_pid = os.getpid()
    source = make_url(config.get_database_url())
    if source.host not in ("localhost", "127.0.0.1", "::1"):
        raise SystemExit("Browser fixtures require a local PostgreSQL server")
    name = "fractal_browser_test_" + uuid.uuid4().hex[:12]
    admin = create_engine(source.set(database="postgres"), isolation_level="AUTOCOMMIT")
    with admin.connect() as connection:
        connection.execute(text(f'CREATE DATABASE "{name}"'))
    database = source.set(database=name)
    type(config).DATABASE_URL = database.render_as_string(hide_password=False)
    os.environ["DATABASE_URL"] = config.DATABASE_URL
    engine = None
    try:
        import models
        from models import (
            AgentGrant,
            AgentCredential,
            AgentOAuthClient,
            ActivityDefinition,
            ActivityInstance,
            AppSetting,
            Goal,
            GoalLevel,
            Program,
            ProgramBlock,
            ProgramDay,
            ProgramDayOccurrenceSchedule,
            Session,
            SignupInviteKey,
            User,
        )
        from datetime import datetime, timedelta, timezone
        from services._admin_common import hash_invite_key

        engine = models.get_engine()
        if engine.url.database != name:
            raise RuntimeError("Browser fixture database isolation failed")
        models.init_db(engine)
        with models.get_session(engine) as db:
            now = datetime.now(timezone.utc)
            user = User(
                id="browser-user",
                username="browser_user",
                email="browser@example.invalid",
                terms_accepted_version=config.TERMS_VERSION,
                terms_accepted_at=now,
                privacy_accepted_version=config.PRIVACY_VERSION,
                privacy_accepted_at=now,
            )
            user.set_password("BrowserTest123!")
            db.add(user)
            # New accounts with no fractals, one per workflow project, for the first run
            # (e2e/onboarding.spec.js creates a fractal, so projects can't share one).
            for project in ("desktop", "mobile", "webkit"):
                new_user = User(
                    id=f"new-user-{project}",
                    username=f"new_user_{project}",
                    email=f"new-{project}@example.invalid",
                    terms_accepted_version=config.TERMS_VERSION,
                    terms_accepted_at=now,
                    privacy_accepted_version=config.PRIVACY_VERSION,
                    privacy_accepted_at=now,
                )
                new_user.set_password("NewUserTest123!")
                db.add(new_user)
                # An emailed beta invite (e2e/landing.spec.js signs up through its link).
                db.add(SignupInviteKey(
                    key_hash=hash_invite_key(f"browser-invite-{project}"),
                    label=f"Browser invite ({project})",
                    assigned_email=f"invitee-{project}@example.invalid",
                ))
            ultimate_level = GoalLevel(
                id="browser-ultimate-level",
                name="Ultimate Goal",
                rank=0,
                # As migration b5c6d7e8f9a0 seeds it: reviewed yearly.
                uses_reviews=True,
                review_cadence_value=1,
                review_cadence_unit="years",
            )
            db.add(ultimate_level)
            db.flush()
            db.add(AppSetting(
                key="feature_flags",
                value={
                    "ai_agent_connectors": True,
                    "ai_agent_writes": True,
                    "ai_agent_embedded": True,
                    # The seeded Ask AI proposal comes from this origin; with no API key the
                    # provider still lists as unavailable, so nothing calls out.
                    "ai_agent_embedded_openai": True,
                    "ai_agent_embedded_anthropic": False,
                },
            ))
            # Desktop/mobile specs create independent programs under the fixture account.
            # Keep production quota enforcement active without exhausting its free-tier default.
            db.add(AppSetting(key="tier_default_limits", value={"free": {"programs": 50, "sessions": 1000, "goals": 1000, "activities": 1000, "metrics": 1000, "session_templates": 1000}}))
            # desktop-late reruns the program specs at a late-evening clock (playwright.config.js).
            for suffix in ("desktop", "mobile", "desktop-late", "webkit"):
                root_id = f"browser-root-{suffix}"
                db.add(
                    Goal(
                        id=root_id,
                        root_id=root_id,
                        owner_id=user.id,
                        level_id=ultimate_level.id,
                        name=f"Browser Practice {suffix}",
                    )
                )
                db.flush()
                oauth_client = AgentOAuthClient(
                    id=f"browser-agent-client-{suffix}",
                    client_id=f"browser-agent-client-{suffix}",
                    client_name=f"Browser AI {suffix}",
                    redirect_uris=[],
                )
                db.add(oauth_client)
                db.flush()
                db.add(AgentGrant(
                    id=f"browser-agent-grant-{suffix}",
                    user_id=user.id,
                    client_id=oauth_client.id,
                    allowed_roots=[root_id],
                    scopes="goals:read goals:write notes:write",
                    audience=config.AGENT_MCP_RESOURCE_URI,
                    expires_at=now + timedelta(days=30),
                ))
                settings_client = AgentOAuthClient(
                    id=f"browser-settings-agent-client-{suffix}",
                    client_id=f"browser-settings-agent-client-{suffix}",
                    client_name=f"Browser AI Settings {suffix}",
                    redirect_uris=[],
                )
                db.add(settings_client)
                db.flush()
                db.add(AgentGrant(
                    id=f"browser-settings-agent-grant-{suffix}",
                    user_id=user.id,
                    client_id=settings_client.id,
                    allowed_roots=[root_id],
                    scopes="goals:read",
                    audience=config.AGENT_MCP_RESOURCE_URI,
                    expires_at=now + timedelta(days=30),
                ))
                db.flush()
                from services.agent_access_service import _token_hash
                db.add(AgentCredential(
                    id=f"browser-agent-credential-{suffix}",
                    token_hash=_token_hash(f"browser-agent-access-token-{suffix}"),
                    token_type="access",
                    grant_id=f"browser-agent-grant-{suffix}",
                    client_id=f"browser-agent-client-{suffix}",
                    audience=config.AGENT_MCP_RESOURCE_URI,
                    scopes="goals:read goals:write notes:write",
                    expires_at=now + timedelta(days=30),
                ))
                today = now.date()
                db.add(
                    Program(
                        id=f"browser-program-{suffix}",
                        root_id=root_id,
                        name=f"Daily Practice {suffix}",
                        start_date=datetime.combine(today - timedelta(days=1), datetime.min.time()),
                        end_date=datetime.combine(today + timedelta(days=7), datetime.max.time()),
                        weekly_schedule={},
                    )
                )
                db.add(
                    ProgramBlock(
                        id=f"browser-block-{suffix}",
                        program_id=f"browser-program-{suffix}",
                        name="Month 1",
                        start_date=today - timedelta(days=1),
                        end_date=today + timedelta(days=7),
                    )
                )
                db.flush()
                # Program days belong to the program; specific dates are schedule rows.
                for offset in (0, 1, 3):
                    db.add(
                        ProgramDay(
                            id=f"browser-day-{suffix}-{offset}",
                            program_id=f"browser-program-{suffix}",
                            name="Daily Practice",
                            day_number=offset + 1,
                        )
                    )
                    db.add(
                        ProgramDayOccurrenceSchedule(
                            program_day_id=f"browser-day-{suffix}-{offset}",
                            date=today + timedelta(days=offset),
                        )
                    )
                db.add(
                    Session(
                        id=f"browser-session-{suffix}",
                        root_id=root_id,
                        owner_id=user.id,
                        name=f"Browser Session {suffix}",
                        session_start=now,
                        attributes={
                            "session_data": {
                                "sections": [
                                    {
                                        "id": "practice",
                                        "name": "Practice",
                                        "activity_ids": [f"browser-instance-{suffix}"],
                                    }
                                ]
                            }
                        },
                    )
                )
                db.add(
                    ActivityDefinition(
                        id=f"browser-activity-{suffix}",
                        root_id=root_id,
                        name="Focused Practice",
                        has_metrics=False,
                        has_sets=False,
                    )
                )
                db.flush()
                db.add(
                    ActivityInstance(
                        id=f"browser-instance-{suffix}",
                        root_id=root_id,
                        session_id=f"browser-session-{suffix}",
                        activity_definition_id=f"browser-activity-{suffix}",
                        data={},
                    )
                )
                _seed_performance_fractal(db, suffix, user, ultimate_level, now)
                _seed_goal_heatmap(db, suffix, user, now)
                _seed_time_split(db, suffix, user, ultimate_level, now)
                _seed_planning_fractal(db, suffix, user, ultimate_level, today)
                adjustments_root = f"browser-adjustments-root-{suffix}"
                db.add(Goal(id=adjustments_root, root_id=adjustments_root, owner_id=user.id,
                            level_id=ultimate_level.id, name=f"Browser Adjustments {suffix}"))
                # One unfinished session per fractal: specs that start sessions each get their own
                # fractal so a session left open by one spec can never block another.
                for slug, label in (
                    ("offline", "Offline"),
                    ("circuit-tags", "Circuit Tags"),
                    ("circuit-single-select", "Circuit Single Select"),
                    ("session-tags", "Session Tags"),
                    ("template-plan", "Template Plan"),
                    ("circuit-tag-width", "Circuit Tag Width"),
                    ("session-width", "Session Width"),
                    ("associations", "Associations"),
                    ("scoped-groups", "Scoped Groups"),
                    ("activity-clock", "Activity Clock"),
                    ("quick-session", "Quick Session"),
                    ("ai", "AI"),
                    ("offline-quick", "Offline Quick"),
                    ("offline-circuit", "Offline Circuit"),
                    ("offline-edits", "Offline Edits"),
                    ("offline-ceiling", "Offline Ceiling"),
                    ("offline-expiry", "Offline Expiry"),
                    ("offline-retrying", "Offline Retrying"),
                    ("axis-room", "Axis Room"),
                    ("trend-goals", "Trend Goals"),
                    ("aligned-sessions", "Aligned Sessions"),
                    ("aligned-boards", "Aligned Boards"),
                    ("progress-goals", "Progress Goals"),
                    ("progress-goal-chart", "Progress Goal Chart"),
                    ("sheet-handle", "Sheet Handle"),
                ):
                    spec_root = f"browser-{slug}-root-{suffix}"
                    db.add(Goal(id=spec_root, root_id=spec_root, owner_id=user.id,
                                level_id=ultimate_level.id, name=f"Browser {label} {suffix}"))
            db.commit()
            for suffix in ("desktop", "mobile", "webkit"):
                _seed_embedded_proposal(db, suffix, user)
            db.commit()
            seed_mode = os.environ.get("BROWSER_SERVER_SEED", "showcase").strip().lower()
            if seed_mode == "large":
                seed_large(db, now, config)
            else:
                seed_showcase(db, now, config)
            db.commit()
            if seed_mode != "large":
                _publish_demo_examples(db, now)
                db.commit()
        from app import app
        from extensions import limiter

        # The landing page previews at /landing-preview on local hosts (src/utils/marketingHost.js);
        # production serves it only on the marketing host, so only this fixture server adds the route.
        from blueprints.pages import render_react_app
        app.add_url_rule('/landing-preview', 'landing_preview', render_react_app)

        # RATELIMIT_ENABLED is read from app config, not the environment; every spec logs in
        # through the UI from one address, so the login limit must be off here.
        limiter.enabled = False

        worker_environment = os.environ.copy()
        worker_environment["AGENT_WORKER_IDLE_SECONDS"] = "10"
        worker = subprocess.Popen(
            [sys.executable, str(Path(__file__).resolve().with_name("run_agent_worker.py"))],
            env=worker_environment,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )

        try:
            serve(app)
        finally:
            # A Gunicorn worker that exits unwinds this stack too (it was forked from here);
            # only the process that set everything up may tear it down.
            if os.getpid() != owner_pid:
                os._exit(0)
            worker.terminate()
            try:
                worker.wait(timeout=10)
            except subprocess.TimeoutExpired:
                worker.kill()
                worker.wait(timeout=5)
    finally:
        if os.getpid() != owner_pid:
            os._exit(0)
        if engine is not None:
            models.remove_session()
            engine.dispose()
        with admin.connect() as connection:
            connection.execute(text(f'DROP DATABASE "{name}" WITH (FORCE)'))
        admin.dispose()


if __name__ == "__main__":
    main()
