import datetime
import uuid
import logging

from sqlalchemy import func
from sqlalchemy.orm import selectinload
from sqlalchemy.orm.attributes import flag_modified

import models
from config import config
from models import User, utc_now
from models import ActivityDefinition, ActivityGroup, ActivityInstance, Goal, MetricDefinition, MetricValue, Program, ProgramBlock, ProgramDayStatusOverride, Session, SessionTemplate
from services.account_flags import clear_force_password_change, revoke_user_sessions
from services.email_service import EmailSendError, EmailService
from services.email_templates import (
    render_account_erasure_requested_email,
    render_email_changed_email,
    render_password_changed_email,
)
from services.serializers import calculate_smart_status, format_utc, serialize_user
from services.template_service import STARTER_TEMPLATE_NAME
from services.billing_service import BillingService, BillingUnavailable
from services.quota_service import QuotaService
from services.service_types import JsonDict, ServiceResult
from sqlalchemy.exc import SQLAlchemyError

logger = logging.getLogger(__name__)


class _SystemActor:
    """
    Stand-in actor for the unattended erasure sweep.

    AdminService.hard_delete_user compares the actor id against the target to
    stop an admin deleting themselves from the console. The sweep has no human
    actor, so this sentinel simply never matches a real user id.
    """
    id = "system:erasure-sweep"

ONBOARDING_PREFERENCE_KEY = "onboarding"
ONBOARDING_ROOTS_PREFERENCE_KEY = "onboarding_by_root"
ONBOARDING_VERSION = 3

ONBOARDING_SUBSTEP_DEFAULTS = {
    'break_it_down': {
        'goal_detail_modal_opened': False,
        'goal_timeline_viewed': False,
        'goal_activities_viewed': False,
        'goal_notes_viewed': False,
        'child_goal_created': False,
    },
    'make_goal_smart': {
        'specific': False,
        'measurable': False,
        'achievable': False,
        'reviewed': False,
        'time_bound': False,
        'review_badge': None,
        'goal_id': None,
    },
    'create_activity_metric': {
        'go_to_manage_activities': None,
        'create_activity': False,
        'associate_goal': False,
        'create_activity_group': None,
        'add_metric': False,
        'refine_metrics': None,
    },
    'first_session': {
        'create_template': False,
        'create_session': False,
        'add_activity': False,
        'record_values': False,
        'complete_instance': False,
        'complete_session': False,
    },
    'schedule_program': {
        'program_created': False,
        'program_block_created': False,
        'program_day_completed': False,
        'program_calendar_day_reviewed': False,
    },
}


class UserService:
    def __init__(self, db_session):
        self.db_session = db_session

    def _get_user(self, user_id: str):
        return self.db_session.get(User, user_id)

    def update_preferences(self, user_id: str, data) -> ServiceResult[JsonDict]:
        user = self._get_user(user_id)
        if not user:
            return None, 'User not found', 404

        current_prefs = models._safe_load_json(user.preferences, {})
        new_prefs = data['preferences']
        if isinstance(new_prefs, dict):
            updated_prefs = dict(current_prefs)
            stored_views = updated_prefs.get('flowtree_views')
            updated_prefs.update(new_prefs)
            # Each Goals page saves only its own fractal's view, so views merge per root.
            if 'flowtree_views' in new_prefs:
                updated_prefs['flowtree_views'] = {
                    **(stored_views if isinstance(stored_views, dict) else {}),
                    **new_prefs['flowtree_views'],
                }
            user.preferences = updated_prefs
            flag_modified(user, 'preferences')

        self.db_session.commit()
        logger.info("Updated preferences for user_id=%s", user.id)
        return serialize_user(user), None, 200

    def _load_onboarding_goals(self, user_id: str, root_id: str | None):
        roots_query = self.db_session.query(Goal.id).filter(
            Goal.owner_id == user_id,
            Goal.parent_id.is_(None),
            Goal.deleted_at.is_(None),
        )
        if root_id:
            roots_query = roots_query.filter(Goal.id == root_id)
        root_ids = [row[0] for row in roots_query.all()]
        goals = []
        if root_ids:
            goals = self.db_session.query(Goal).options(
                selectinload(Goal.associated_activities),
                selectinload(Goal.associated_activity_groups),
            ).filter(
                Goal.root_id.in_(root_ids), Goal.deleted_at.is_(None),
            ).all()
        return root_ids, goals

    def _onboarding_progress(self, root_ids: list[str], candidate_goals: list[Goal]) -> JsonDict:
        if not root_ids:
            return {
                "break_it_down": False,
                "make_goal_smart": False,
                "create_activity_metric": False, "first_session": False,
                "schedule_program": False,
            }

        has_child = self.db_session.query(Goal.id).filter(
            Goal.root_id.in_(root_ids), Goal.parent_id.isnot(None), Goal.deleted_at.is_(None),
        ).first() is not None
        has_activity_metric = self.db_session.query(MetricDefinition.id).join(
            ActivityDefinition, ActivityDefinition.id == MetricDefinition.activity_id,
        ).filter(
            ActivityDefinition.root_id.in_(root_ids),
            ActivityDefinition.deleted_at.is_(None),
            MetricDefinition.deleted_at.is_(None),
        ).first() is not None
        has_session = self.db_session.query(Session.id).filter(
            Session.root_id.in_(root_ids), Session.deleted_at.is_(None), Session.completed.is_(True),
        ).first() is not None
        has_program = self.db_session.query(Program.id).filter(Program.root_id.in_(root_ids)).first() is not None
        has_smart_goal = any(all(calculate_smart_status(goal).values()) for goal in candidate_goals)
        return {
            "break_it_down": has_child,
            "create_activity_metric": has_activity_metric,
            "first_session": has_session,
            "schedule_program": has_program,
            "make_goal_smart": has_smart_goal,
        }

    def _onboarding_substeps(self, root_id: str | None, state: JsonDict, goals: list[Goal]) -> JsonDict:
        if not root_id:
            return {}
        children = [goal for goal in goals if goal.parent_id is not None]

        best_smart_goal = None
        best_smart_status = {key: False for key in ('specific', 'measurable', 'achievable', 'reviewed', 'time_bound')}
        for goal in goals:
            status = calculate_smart_status(goal)
            if sum(status.values()) > sum(best_smart_status.values()):
                best_smart_goal, best_smart_status = goal, status

        has_activity = self.db_session.query(ActivityDefinition.id).filter(
            ActivityDefinition.root_id == root_id,
            ActivityDefinition.deleted_at.is_(None),
        ).first() is not None
        has_activity_goal = self.db_session.query(ActivityDefinition.id).filter(
            ActivityDefinition.root_id == root_id,
            ActivityDefinition.deleted_at.is_(None),
            ActivityDefinition.associated_goals.any(),
        ).first() is not None
        has_group_goal = self.db_session.query(ActivityGroup.id).filter(
            ActivityGroup.root_id == root_id,
            ActivityGroup.deleted_at.is_(None),
            ActivityGroup.associated_goals.any(),
        ).first() is not None
        has_metric = self.db_session.query(MetricDefinition.id).join(
            ActivityDefinition, ActivityDefinition.id == MetricDefinition.activity_id,
        ).filter(
            ActivityDefinition.root_id == root_id,
            ActivityDefinition.deleted_at.is_(None),
            MetricDefinition.deleted_at.is_(None),
            MetricDefinition.is_active.is_(True),
        ).first() is not None

        instance_count, has_instance_data, has_completed_instance = self.db_session.query(
            func.count(ActivityInstance.id),
            func.bool_or(func.coalesce(func.compact_jsonb_octet_length(ActivityInstance.data), 0) > 2),
            func.bool_or(ActivityInstance.completed.is_(True)),
        ).filter(
            ActivityInstance.root_id == root_id,
            ActivityInstance.deleted_at.is_(None),
        ).one()
        has_metric_values = self.db_session.query(MetricValue.id).join(
            ActivityInstance, ActivityInstance.id == MetricValue.activity_instance_id,
        ).filter(
            ActivityInstance.root_id == root_id,
            ActivityInstance.deleted_at.is_(None),
        ).first() is not None
        session_count, has_completed_session = self.db_session.query(
            func.count(Session.id),
            func.bool_or(Session.completed.is_(True)),
        ).filter(
            Session.root_id == root_id,
            Session.deleted_at.is_(None),
        ).one()
        # New fractals are auto-seeded with the starter template, so "created a
        # template" means a user-authored (non-starter) template exists.
        has_custom_template = self.db_session.query(SessionTemplate.id).filter(
            SessionTemplate.root_id == root_id,
            SessionTemplate.deleted_at.is_(None),
            SessionTemplate.name != STARTER_TEMPLATE_NAME,
        ).first() is not None
        has_program = self.db_session.query(Program.id).filter(Program.root_id == root_id).first() is not None
        has_program_block = self.db_session.query(ProgramBlock.id).join(Program).filter(
            Program.root_id == root_id,
        ).first() is not None
        has_completed_program_day = (
            self.db_session.query(Session.id).filter(
                Session.root_id == root_id,
                Session.program_day_id.isnot(None),
                Session.completed.is_(True),
                Session.deleted_at.is_(None),
            ).first() is not None
            or self.db_session.query(ProgramDayStatusOverride.id).join(Program).filter(
                Program.root_id == root_id,
                ProgramDayStatusOverride.status == 'complete',
            ).first() is not None
        )
        visited = set(state.get('visited') or [])

        return {
            'break_it_down': {
                'goal_detail_modal_opened': 'goal_detail_modal' in visited,
                'goal_timeline_viewed': 'goal_timeline' in visited,
                'goal_activities_viewed': 'goal_activities' in visited,
                'goal_notes_viewed': 'goal_notes' in visited,
                'child_goal_created': bool(children),
            },
            'make_goal_smart': {
                **best_smart_status,
                'review_badge': None,
                'goal_id': best_smart_goal.id if best_smart_goal else None,
            },
            'create_activity_metric': {
                'go_to_manage_activities': None,
                'create_activity': has_activity,
                'associate_goal': has_activity_goal or has_group_goal,
                'create_activity_group': None,
                'add_metric': has_metric,
                'refine_metrics': None,
            },
            'first_session': {
                'create_template': has_custom_template,
                'create_session': bool(session_count),
                'add_activity': bool(instance_count),
                'record_values': has_metric_values or bool(has_instance_data),
                'complete_instance': bool(has_completed_instance),
                'complete_session': bool(has_completed_session),
            },
            'schedule_program': {
                'program_created': has_program,
                'program_block_created': has_program_block,
                'program_day_completed': has_completed_program_day,
                'program_calendar_day_reviewed': bool(
                    {'calendar_day_modal', 'program_calendar_day_reviewed'} & visited
                ),
            },
        }

    @staticmethod
    def _persisted_onboarding_facts(state: JsonDict, *, root_id: str | None):
        completed_steps = set(state.get('completed_steps') or [])
        progress = {
            step_id: step_id in completed_steps
            for step_id in ONBOARDING_SUBSTEP_DEFAULTS
        }
        if not root_id:
            return progress, {}

        completed_substeps = state.get('completed_substeps') or {}
        substeps = {}
        for step_id, defaults in ONBOARDING_SUBSTEP_DEFAULTS.items():
            completed = set(completed_substeps.get(step_id) or [])
            substeps[step_id] = {
                key: (value if value is None else key in completed)
                for key, value in defaults.items()
            }
        return progress, substeps

    @staticmethod
    def _normalize_onboarding_state(raw) -> JsonDict:
        state = raw if isinstance(raw, dict) else {}
        completed_substeps = state.get("completed_substeps") or {}
        if 'supporting_goal' in completed_substeps.get('break_it_down', []):
            completed_substeps = {**completed_substeps, 'break_it_down': [
                *completed_substeps['break_it_down'], 'child_goal_created',
            ]}
        if 'calendar_day_modal_opened' in completed_substeps.get('schedule_program', []):
            completed_substeps = {**completed_substeps, 'schedule_program': [
                *completed_substeps['schedule_program'], 'program_calendar_day_reviewed',
            ]}
        return {
            "version": ONBOARDING_VERSION,
            "revision": int(state.get("revision") or 0),
            "status": state.get("status") if state.get("status") in {"active", "dismissed", "completed"} else None,
            "visited": list(dict.fromkeys(state.get("visited") or [])),
            "completed_steps": list(dict.fromkeys(state.get("completed_steps") or [])),
            "completed_substeps": {
                step_id: list(dict.fromkeys(substep_ids or []))
                for step_id, substep_ids in completed_substeps.items()
                if isinstance(step_id, str) and isinstance(substep_ids, list)
            } if isinstance(completed_substeps, dict) else {},
        }

    @staticmethod
    def _merge_persisted_onboarding_achievements(state: JsonDict, progress: JsonDict, substeps: JsonDict):
        """Make observed onboarding achievements monotonic within a fractal."""
        completed_steps = set(state.get("completed_steps") or [])
        completed_steps.update(step_id for step_id, done in progress.items() if done is True)

        completed_substeps = {
            step_id: set(substep_ids)
            for step_id, substep_ids in (state.get("completed_substeps") or {}).items()
        }
        for step_id, facts in substeps.items():
            achieved = completed_substeps.setdefault(step_id, set())
            achieved.update(fact_id for fact_id, done in facts.items() if done is True)

        merged_progress = {
            step_id: done is True or step_id in completed_steps
            for step_id, done in progress.items()
        }
        merged_substeps = {
            step_id: {
                fact_id: (done is True or fact_id in completed_substeps.get(step_id, set()))
                if isinstance(done, bool) else done
                for fact_id, done in facts.items()
            }
            for step_id, facts in substeps.items()
        }
        persisted = {
            **state,
            "completed_steps": sorted(completed_steps),
            "completed_substeps": {
                step_id: sorted(fact_ids)
                for step_id, fact_ids in completed_substeps.items()
                if fact_ids
            },
        }
        return persisted, merged_progress, merged_substeps

    def initialize_onboarding_for_root(self, user_id: str, root_id: str) -> None:
        user = self._get_user(user_id)
        if not user:
            return
        preferences = models._safe_load_json(user.preferences, {}) or {}
        root_states = dict(preferences.get(ONBOARDING_ROOTS_PREFERENCE_KEY) or {})
        root_states[root_id] = self._normalize_onboarding_state({"status": "active"})
        preferences[ONBOARDING_ROOTS_PREFERENCE_KEY] = root_states
        user.preferences = preferences
        flag_modified(user, 'preferences')

    def remove_onboarding_for_root(self, user_id: str, root_id: str) -> None:
        user = self._get_user(user_id)
        if not user:
            return
        preferences = models._safe_load_json(user.preferences, {}) or {}
        root_states = dict(preferences.get(ONBOARDING_ROOTS_PREFERENCE_KEY) or {})
        if root_states.pop(root_id, None) is None:
            return
        preferences[ONBOARDING_ROOTS_PREFERENCE_KEY] = root_states
        user.preferences = preferences
        flag_modified(user, 'preferences')

    def get_onboarding(self, user_id: str, root_id: str | None = None) -> ServiceResult[JsonDict]:
        user = self._get_user(user_id)
        if not user:
            return None, 'User not found', 404
        if root_id and not self.db_session.query(Goal.id).filter(
            Goal.id == root_id,
            Goal.owner_id == user_id,
            Goal.parent_id.is_(None),
            Goal.deleted_at.is_(None),
        ).first():
            return None, 'Fractal not found or access denied', 404
        preferences = models._safe_load_json(user.preferences, {}) or {}
        root_states = preferences.get(ONBOARDING_ROOTS_PREFERENCE_KEY) or {}
        raw_state = root_states.get(root_id) if root_id else preferences.get(ONBOARDING_PREFERENCE_KEY)
        state = self._normalize_onboarding_state(raw_state)
        persisted_terminal = isinstance(raw_state, dict) and (
            state["status"] == "dismissed"
            or set(ONBOARDING_SUBSTEP_DEFAULTS).issubset(state.get("completed_steps") or [])
        )
        if persisted_terminal:
            progress, substeps = self._persisted_onboarding_facts(state, root_id=root_id)
        else:
            root_ids, goals = self._load_onboarding_goals(user_id, root_id)
            progress = self._onboarding_progress(root_ids, goals)
            substeps = self._onboarding_substeps(root_id, state, goals)
        returning_user = state["status"] is None and not isinstance(raw_state, dict) and any(progress.values())
        effective_status = state["status"] or ("dismissed" if returning_user else "active")
        state, progress, substeps = self._merge_persisted_onboarding_achievements(state, progress, substeps)
        if root_id and isinstance(raw_state, dict) and state != self._normalize_onboarding_state(raw_state):
            root_states = dict(root_states)
            root_states[root_id] = state
            preferences[ONBOARDING_ROOTS_PREFERENCE_KEY] = root_states
            user.preferences = preferences
            flag_modified(user, 'preferences')
            self.db_session.commit()
        completed = progress
        if all(completed.values()):
            effective_status = "completed"
        return {**state, "root_id": root_id, "persisted": isinstance(raw_state, dict), "status": effective_status, "steps": completed, "substeps": substeps}, None, 200

    def update_onboarding(self, user_id: str, data, *, root_id: str | None = None) -> ServiceResult[JsonDict]:
        user = self._get_user(user_id)
        if not user:
            return None, 'User not found', 404
        if root_id and not self.db_session.query(Goal.id).filter(
            Goal.id == root_id,
            Goal.owner_id == user_id,
            Goal.parent_id.is_(None),
            Goal.deleted_at.is_(None),
        ).first():
            return None, 'Fractal not found or access denied', 404
        preferences = models._safe_load_json(user.preferences, {}) or {}
        root_states = dict(preferences.get(ONBOARDING_ROOTS_PREFERENCE_KEY) or {})
        current = self._normalize_onboarding_state(
            root_states.get(root_id) if root_id else preferences.get(ONBOARDING_PREFERENCE_KEY)
        )
        if data["revision"] != current["revision"]:
            payload, _, _ = self.get_onboarding(user_id, root_id)
            return payload, 'Onboarding state changed in another tab', 409
        if data.get("restart"):
            next_state = self._normalize_onboarding_state({
                "status": "active",
                "completed_steps": current["completed_steps"],
                "completed_substeps": current["completed_substeps"],
            })
        else:
            next_state = dict(current)
            for key in ("status", "visited"):
                if data.get(key) is not None:
                    next_state[key] = data[key]
        next_state["revision"] = current["revision"] + 1
        if root_id:
            root_states[root_id] = next_state
            preferences[ONBOARDING_ROOTS_PREFERENCE_KEY] = root_states
        else:
            preferences[ONBOARDING_PREFERENCE_KEY] = next_state
        user.preferences = preferences
        flag_modified(user, 'preferences')
        self.db_session.commit()
        return self.get_onboarding(user_id, root_id)

    def get_account_usage(self, user_id: str, root_ids=None) -> ServiceResult[JsonDict]:
        return QuotaService(self.db_session).get_account_usage(user_id, root_ids=root_ids)

    def _send_security_notice(self, *, to: str, rendered, template_key: str, user_id: str):
        """Best-effort security notification; must never fail the request."""
        if (config.EMAIL_PROVIDER or 'disabled') == 'disabled':
            return
        try:
            EmailService(self.db_session).send_email(
                to=to,
                subject=rendered["subject"],
                html=rendered["html"],
                text=rendered["text"],
                template_key=template_key,
                entity_type="user",
                entity_id=user_id,
                recipient_user_id=user_id,
            )
            self.db_session.commit()
        except EmailSendError:
            # send_email already marked the delivery event failed; keep it.
            self.db_session.commit()
            logger.warning("Security notice email failed template=%s user_id=%s", template_key, user_id)
        except SQLAlchemyError:
            self.db_session.rollback()
            logger.exception("Security notice email errored template=%s user_id=%s", template_key, user_id)

    def update_password(self, user_id: str, data) -> ServiceResult[JsonDict]:
        user = self._get_user(user_id)
        if not user:
            return None, 'User not found', 404
        if not user.check_password(data['current_password']):
            return None, 'Invalid current password', 401

        user.set_password(data['new_password'])
        cleared_forced_change = clear_force_password_change(user)
        revoke_user_sessions(user)
        self.db_session.commit()
        logger.info(
            "Updated password for user_id=%s cleared_forced_change=%s",
            user.id,
            cleared_forced_change,
        )
        self._send_security_notice(
            to=user.email,
            rendered=render_password_changed_email(),
            template_key="password_changed_notice",
            user_id=user.id,
        )
        return {"message": "Password updated successfully"}, None, 200

    def update_email(self, user_id: str, data) -> ServiceResult[JsonDict]:
        user = self._get_user(user_id)
        if not user:
            return None, 'User not found', 404
        if not user.check_password(data['password']):
            return None, 'Invalid password', 401

        existing = self.db_session.query(User).filter(func.lower(User.email) == data['email'].lower()).first()
        if existing and existing.id != user.id:
            return None, 'Email already in use', 400

        old_email = user.email
        user.email = data['email']
        self.db_session.commit()
        logger.info("Updated email for user_id=%s", user.id)
        BillingService.update_email(user)
        # Notify the OLD address so a hijacked account still alerts its owner.
        self._send_security_notice(
            to=old_email,
            rendered=render_email_changed_email(user.email),
            template_key="email_changed_notice",
            user_id=user.id,
        )
        return serialize_user(user), None, 200

    def update_username(self, user_id: str, data) -> ServiceResult[JsonDict]:
        user = self._get_user(user_id)
        if not user:
            return None, 'User not found', 404
        if not user.check_password(data['password']):
            return None, 'Incorrect password', 401

        existing = self.db_session.query(User).filter(
            func.lower(User.username) == data['username'].lower(),
            User.id != user.id,
        ).first()
        if existing:
            return None, 'Username already exists', 400

        user.username = data['username']
        self.db_session.commit()
        logger.info("Updated username for user_id=%s", user.id)
        return serialize_user(user), None, 200

    def delete_account(self, user_id: str, data) -> ServiceResult[JsonDict]:
        """
        Request erasure of the account and everything in it.

        This schedules permanent deletion once ACCOUNT_ERASURE_GRACE_DAYS has
        elapsed; the sweep in
        ``execute_due_erasures`` performs the actual hard delete.

        The grace window is deliberate. It is what the Privacy Policy promises,
        and it means an accidental or coerced deletion can still be reversed
        while the request is pending. The identity row is NOT anonymized here:
        doing so would destroy the email needed to confirm or cancel the
        request, and would leave the user's content orphaned rather than
        deleted, which is the behaviour this replaces.
        """
        user = self._get_user(user_id)
        if not user:
            return None, 'User not found', 404
        if not user.check_password(data['password']):
            return None, 'Invalid password', 401

        if user.erasure_requested_at:
            scheduled_for = self._erasure_due_at(user.erasure_requested_at)
            return {
                "message": "Account deletion is already scheduled",
                "erasure_requested_at": format_utc(user.erasure_requested_at),
                "scheduled_deletion_at": format_utc(scheduled_for),
                "grace_days": config.ACCOUNT_ERASURE_GRACE_DAYS,
            }, None, 200

        # Before anything is scheduled: an account on its way out must not be charged again.
        # The row stays locked until the request is saved, so no checkout can start in between.
        try:
            billing = BillingService(self.db_session)
            billing.lock_user(user_id)
            billing.stop_renewal(user)
        except BillingUnavailable:
            logger.exception("Subscription not cancelled for user_id=%s", user.id)
            return None, "We couldn't cancel your subscription, so nothing was deleted. Please try again.", 503

        requested_at = utc_now()
        user.erasure_requested_at = requested_at
        # Destroy cloud credentials as soon as erasure is requested; originals remain in the provider.
        from services.storage_connection_service import StorageConnectionService
        StorageConnectionService(self.db_session).disconnect_all(user_id)
        # The account stays active during the grace window. Deactivating here
        # would lock the user out of the very endpoint that cancels the
        # request (token_required rejects inactive users), turning a reversible
        # 30-day window into an immediate, irreversible lockout.
        self.db_session.commit()

        # Reuses the shared best-effort notice helper: a failed confirmation
        # email must not roll back a deletion the user already asked for.
        due_at = self._erasure_due_at(requested_at)
        self._send_security_notice(
            to=user.email,
            rendered=render_account_erasure_requested_email(
                due_at.strftime("%d %B %Y"),
                config.ACCOUNT_ERASURE_GRACE_DAYS,
            ),
            template_key="account_erasure_requested",
            user_id=user.id,
        )

        logger.info(
            "Erasure requested for user_id=%s, scheduled in %s days",
            user.id,
            config.ACCOUNT_ERASURE_GRACE_DAYS,
        )
        return {
            "message": "Account deletion scheduled",
            "erasure_requested_at": format_utc(requested_at),
            "scheduled_deletion_at": format_utc(self._erasure_due_at(requested_at)),
            "grace_days": config.ACCOUNT_ERASURE_GRACE_DAYS,
        }, None, 200

    def cancel_account_deletion(self, user_id: str) -> ServiceResult[JsonDict]:
        """Reverse a pending erasure request during the grace window."""
        user = self._get_user(user_id)
        if not user:
            return None, 'User not found', 404
        if not user.erasure_requested_at:
            return None, 'No pending deletion request', 400

        user.erasure_requested_at = None
        self.db_session.commit()
        logger.info("Erasure cancelled for user_id=%s", user.id)
        return {"message": "Account deletion cancelled"}, None, 200

    @staticmethod
    def _erasure_due_at(requested_at):
        requested_at = UserService._as_aware_utc(requested_at)
        return requested_at + datetime.timedelta(days=config.ACCOUNT_ERASURE_GRACE_DAYS)

    @staticmethod
    def _as_aware_utc(value):
        if value is None:
            return None
        if value.tzinfo is None:
            return value.replace(tzinfo=datetime.timezone.utc)
        return value.astimezone(datetime.timezone.utc)

    def execute_due_erasures(self, now=None) -> JsonDict:
        """
        Hard delete every account whose grace window has elapsed.

        Reuses AdminService.hard_delete_user so there is exactly one deletion
        cascade in the codebase rather than a second one that could drift.
        Each account commits independently: one failure must not block the
        rest of the sweep.
        """
        from services.admin_service import AdminService

        now = self._as_aware_utc(now or utc_now())
        cutoff = now - datetime.timedelta(days=config.ACCOUNT_ERASURE_GRACE_DAYS)

        due_users = self.db_session.query(User).filter(
            User.erasure_requested_at.isnot(None),
            User.erasure_requested_at <= cutoff,
        ).all()

        deleted, failed = [], []
        for user in due_users:
            user_id = user.id
            try:
                # hard_delete_user refuses self-deletion, so pass a distinct
                # sentinel actor rather than the user being erased.
                _, error, _ = AdminService(self.db_session).hard_delete_user(
                    user_id,
                    _SystemActor(),
                )
                if error:
                    failed.append({"user_id": user_id, "error": error})
                else:
                    deleted.append(user_id)
            except Exception as exc:  # pragma: no cover - defensive
                self.db_session.rollback()
                logger.exception("Erasure failed for user_id=%s", user_id)
                failed.append({"user_id": user_id, "error": str(exc)})

        logger.info("Erasure sweep deleted=%s failed=%s", len(deleted), len(failed))
        return {"deleted_count": len(deleted), "deleted_user_ids": deleted, "failed": failed}
