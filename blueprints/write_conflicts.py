"""Run a write again when another request changed the same rows first.

Goals carry a version (``version_id_col``), so a write based on an outdated read is refused by the
database and nothing of it is saved. Running the request again then applies it to the current rows.
"""
import copy
import random
import time
from functools import wraps

from flask import g, request
from sqlalchemy.exc import DBAPIError
from sqlalchemy.orm.exc import StaleDataError

from blueprints.api_utils import WriteConflict, get_db_session
from models import User
from services.completion_handlers import clear_achievement_context, clear_live_progress

MAX_ATTEMPTS = 5
# PostgreSQL: serialization failure and deadlock. Both undo the whole transaction.
CONFLICT_SQLSTATES = {'40001', '40P01'}


def is_write_conflict(error) -> bool:
    if isinstance(error, StaleDataError):
        return True
    return isinstance(error, DBAPIError) and getattr(error.orig, 'pgcode', None) in CONFLICT_SQLSTATES


def retries_write_conflicts(handler):
    """Place directly below ``token_required``, above anything that reads the body.

    The handler answers database errors with ``internal_error``, which raises ``WriteConflict``
    here instead while there are tries left; the last one answers as before.
    """
    @wraps(handler)
    def wrapper(current_user, *args, **kwargs):
        user_id = current_user.id
        body = request.get_json(silent=True)
        original = copy.deepcopy(body) if isinstance(body, dict) else {}
        try:
            for attempt in range(1, MAX_ATTEMPTS):
                g.write_conflict_check = is_write_conflict
                try:
                    return handler(current_user, *args, **kwargs)
                except WriteConflict:
                    time.sleep(random.uniform(0, 0.02 * attempt))
                # Completions the refused try worked out were never saved, so they aren't announced.
                clear_achievement_context()
                clear_live_progress()
                # The handler closed its session, which detached the user, and may have edited the body.
                g.current_user = current_user = get_db_session().get(User, user_id)
                if isinstance(body, dict):
                    body.clear()
                    body.update(copy.deepcopy(original))
            g.write_conflict_check = None
            return handler(current_user, *args, **kwargs)
        finally:
            g.write_conflict_check = None
    return wrapper
