"""What an admin support session may reach (see services/admin_support_service.py).

A request naming a session in the X-Support-Session header runs as the viewed
account, so every page reads exactly as it does for its owner. Fail closed:
the session must be the caller's own and still open, the caller still an
admin, the endpoint not denied below, and any fractal it names the target's.
Read-only sessions never write. tests/integration/test_support_access.py walks
the whole URL map so a new route can't slip past this list unclassified.
"""
from flask import g, jsonify, request

from models import AdminSupportSession, User, validate_root_goal
from services.admin_support_service import is_support_session_open, record_support_audit

SUPPORT_SESSION_HEADER = 'X-Support-Session'

# The account itself, its devices and connections, AI agents and admin tooling
# stay the owner's own: a support session sees what the owner sees in the app,
# never what only the owner may do with the account.
SUPPORT_DENIED_BLUEPRINTS = frozenset({
    'admin',
    'agent',
    'agent_internal',
    'agent_metadata',
    'agent_oauth',
    'auth',
    'billing',
    'device_auth',
    'storage',
    'sync',
    'telemetry',
})

# POSTs that only read: their input is too large or structured for a query string.
# Each one writes nothing, so a read-only session may call it.
SUPPORT_READING_POSTS = frozenset({
    'activities.preview_activity_tag_catalog_merge',
    'analytics_api.run_analytics_query',
    'goals.preview_goal_condition',
    'sessions.preview_session_goal_scope',
})

_READ_METHODS = frozenset({'GET', 'HEAD'})


def is_support_request():
    return bool(request.headers.get(SUPPORT_SESSION_HEADER))


def _deny(message, status, code):
    return None, (jsonify({'error': message, 'code': code}), status)


def authorize_support_request(db_session, actor, view_kwargs):
    """Return (target_user, None) to serve the request as the viewed account, or (None, response)."""
    session_id = request.headers.get(SUPPORT_SESSION_HEADER)
    if not getattr(actor, 'is_admin', False):
        return _deny('Admin access required', 403, 'support_session_ended')
    support_session = db_session.get(AdminSupportSession, session_id)
    if (
        not support_session
        or support_session.actor_user_id != actor.id
        or not is_support_session_open(support_session)
    ):
        return _deny('Support session has ended', 403, 'support_session_ended')
    if (request.blueprint or '').split('.')[0] in SUPPORT_DENIED_BLUEPRINTS:
        return _deny('Not available while viewing another account', 403, 'support_not_available')

    reads = request.method in _READ_METHODS or request.endpoint in SUPPORT_READING_POSTS
    if support_session.mode == 'read_only' and not reads:
        return _deny('Admin read-only access does not permit changes', 403, 'support_read_only')

    target = db_session.query(User).filter(
        User.id == support_session.target_user_id,
        User.is_active.is_(True),
    ).first()
    if not target:
        return _deny('User not found', 404, 'support_session_ended')
    # A fractal named in the path or the query (goal levels take it as ?root_id=) must be the target's.
    root_id = view_kwargs.get('root_id') or request.args.get('root_id')
    if root_id and not validate_root_goal(db_session, root_id, owner_id=target.id):
        return None, (jsonify({'error': 'Fractal not found'}), 404)

    if not reads:
        # Fails closed: the write is refused if its audit record can't be kept.
        record_support_audit(
            db_session, support_session, 'support_write',
            method=request.method, endpoint=request.endpoint, path=request.path, root_id=root_id,
        )
        db_session.commit()
        db_session.refresh(target)

    db_session.expunge(target)
    g.support_session_id = support_session.id
    g.admin_actor_user_id = actor.id
    g.admin_target_user_id = target.id
    g.admin_mode = support_session.mode
    return target, None
