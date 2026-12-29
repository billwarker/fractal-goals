import logging
import sys

from flask import g, jsonify, request
from sqlalchemy.exc import SQLAlchemyError

from models import Goal, get_scoped_session, validate_root_goal

logger = logging.getLogger(__name__)


def require_owned_root(db_session, root_id: str, user_id: str):
    """Return root if owned by user, else None."""
    return validate_root_goal(db_session, root_id, owner_id=user_id)


def get_goal_in_root(db_session, root_id: str, goal_id: str):
    """Fetch a non-deleted goal scoped to a root."""
    return db_session.query(Goal).filter(
        Goal.id == goal_id,
        Goal.root_id == root_id,
        Goal.deleted_at.is_(None),
    ).first()


class WriteConflict(Exception):
    """Another request changed the same rows first, and this one is to run again (write_conflicts.py)."""


def internal_error(logger, message: str = "Internal server error"):
    error = sys.exc_info()[1]
    is_conflict = getattr(g, "write_conflict_check", None)
    if is_conflict is not None and is_conflict(error):
        raise WriteConflict from error
    logger.exception(message)
    return jsonify({"error": "Internal server error"}), 500


def get_db_session():
    """Return the request-scoped DB session, creating it if needed."""
    db_session = getattr(g, "db_session", None)
    if db_session is None:
        db_session = get_scoped_session()
        g.db_session = db_session
    return db_session


def parse_optional_pagination(req, *, max_limit: int = 200):
    """
    Parse optional pagination params from query string.
    Returns (limit, offset) where each may be None if not provided.
    """
    limit = req.args.get("limit")
    offset = req.args.get("offset")

    if limit is None and offset is None:
        return None, None

    try:
        limit_val = int(limit) if limit is not None else 50
        offset_val = int(offset) if offset is not None else 0
    except ValueError:
        return 50, 0

    limit_val = max(1, min(limit_val, max_limit))
    offset_val = max(0, offset_val)
    return limit_val, offset_val


def error_body(error):
    """Coded domain errors are already a body ({error, code, ...}); plain messages are wrapped."""
    return error if isinstance(error, dict) else {"error": error}


def service_call(call, message):
    """Answer a route with one service call `(payload, error, status)`, on a session of its own."""
    db_session = get_db_session()
    try:
        payload, error, status = call(db_session)
        return jsonify(error_body(error) if error else payload), status
    except SQLAlchemyError:
        db_session.rollback()
        return internal_error(logger, message)
    finally:
        db_session.close()


def service_response(payload, error, status):
    if error:
        body = {"error": error}
        if payload is not None:
            body["details"] = payload
        return jsonify(body), status
    return jsonify(payload), status
