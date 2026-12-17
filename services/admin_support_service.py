"""Admin support sessions: an administrator viewing one account as its owner.

The request boundary is blueprints/support_access.py. This service owns the
session lifecycle and its audit rows: one when a session starts, one when it
ends, and one per write made in it (written by the boundary).
"""
from datetime import datetime, timedelta

from models import AdminAuditEvent, AdminSupportSession, User, utc_now, validate_root_goal
from models.user import SUPPORT_SESSION_MODES
from services.serializers import format_utc
from services.service_types import JsonDict, ServiceResult

SUPPORT_SESSION_LIFETIME = timedelta(hours=8)
# Saved Goals views and completed-goal colours: read from the signed-in account by the
# client, so a support session supplies the viewed account's instead.
SUPPORT_DISPLAY_PREFERENCES = ('flowtree_views', 'completed_primary_color', 'completed_secondary_color')


def _naive_utc(value: datetime) -> datetime:
    # Columns are naive UTC; utc_now() is aware.
    return value.replace(tzinfo=None) if value.tzinfo else value


def is_support_session_open(support_session, now: datetime | None = None) -> bool:
    expires_at: datetime = support_session.expires_at
    return support_session.ended_at is None and _naive_utc(expires_at) > _naive_utc(now or utc_now())


def record_support_audit(db_session, support_session, action, **metadata) -> None:
    db_session.add(AdminAuditEvent(
        actor_user_id=support_session.actor_user_id,
        action=action,
        target_user_id=support_session.target_user_id,
        target_label=f'user:{support_session.target_user_id}' if support_session.target_user_id else None,
        event_metadata={'support_session_id': support_session.id, 'mode': support_session.mode, **metadata},
    ))


def _serialize_target(target) -> JsonDict:
    """The viewed account, with the display preferences that make the app look as it does to its owner."""
    preferences = target.preferences or {}
    return {
        'id': target.id,
        'username': target.username,
        'preferences': {key: preferences[key] for key in SUPPORT_DISPLAY_PREFERENCES if key in preferences},
    }


class AdminSupportService:
    def __init__(self, db_session):
        self.db_session = db_session

    @staticmethod
    def serialize(support_session, target) -> JsonDict:
        return {
            'id': support_session.id,
            'mode': support_session.mode,
            'root_id': support_session.root_id,
            'started_at': format_utc(support_session.started_at),
            'expires_at': format_utc(support_session.expires_at),
            'ended_at': format_utc(support_session.ended_at),
            'target': _serialize_target(target) if target else None,
        }

    def start(self, actor, user_id, mode, root_id) -> ServiceResult[JsonDict]:
        if mode not in SUPPORT_SESSION_MODES:
            return None, 'Invalid support mode', 400
        target = self.db_session.query(User).filter(User.id == user_id, User.is_active.is_(True)).first()
        if not target:
            return None, 'User not found', 404
        if target.id == actor.id:
            return None, 'Open your own fractals directly', 400
        if root_id and not validate_root_goal(self.db_session, root_id, owner_id=target.id):
            return None, 'Fractal not found', 404
        now = utc_now()
        support_session = AdminSupportSession(
            actor_user_id=actor.id,
            target_user_id=target.id,
            mode=mode,
            root_id=root_id,
            started_at=now,
            expires_at=now + SUPPORT_SESSION_LIFETIME,
        )
        self.db_session.add(support_session)
        self.db_session.flush()
        record_support_audit(self.db_session, support_session, 'support_session_started', root_id=root_id)
        self.db_session.commit()
        return self.serialize(support_session, target), None, 201

    def _owned(self, actor, session_id):
        support_session = self.db_session.get(AdminSupportSession, session_id)
        if not support_session or support_session.actor_user_id != actor.id:
            return None
        return support_session

    def get(self, actor, session_id) -> ServiceResult[JsonDict]:
        support_session = self._owned(actor, session_id)
        if not support_session or not is_support_session_open(support_session):
            return None, 'Support session has ended', 404
        return self.serialize(support_session, support_session.target), None, 200

    def end(self, actor, session_id) -> ServiceResult[JsonDict]:
        support_session = self._owned(actor, session_id)
        if not support_session:
            return None, 'Support session not found', 404
        if support_session.ended_at is None:
            support_session.ended_at = utc_now()
            record_support_audit(self.db_session, support_session, 'support_session_ended')
            self.db_session.commit()
        return self.serialize(support_session, support_session.target), None, 200
