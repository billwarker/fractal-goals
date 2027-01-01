"""Shared helpers for the app_settings key/value store.

Mirrors the pattern used by LandingPublishService/FeatureFlagService:
deepcopy on read so callers can't mutate cached state, get-or-create plus
flag_modified on write so in-place JSON updates persist. Callers own the
commit.
"""
from copy import deepcopy

from sqlalchemy.orm.attributes import flag_modified

from models import AppSetting, format_utc, utc_now

# Keys owned by the admin usage/telemetry surface.
TELEMETRY_RETENTION_KEY = "telemetry_retention"
ANALYTICS_EXPORT_STATE_KEY = "analytics_export_state"
DATA_RETENTION_STATE_KEY = "data_retention_state"
DATABASE_BACKUP_STATE_KEY = "database_backup_state"


def get_app_setting(db_session, key: str, default=None):
    setting = db_session.get(AppSetting, key)
    if setting is None or setting.value is None:
        return deepcopy(default)
    return deepcopy(setting.value)


def set_app_setting(db_session, key: str, value):
    setting = db_session.get(AppSetting, key)
    if setting is None:
        setting = AppSetting(key=key, value=value)
        db_session.add(setting)
    else:
        setting.value = value
        flag_modified(setting, "value")
    return setting


def record_job_run(db_session, key: str, *, succeeded: bool, now=None, **on_success) -> dict:
    """Note a scheduled job's run, so Admin can show when it last succeeded. Only a success changes on_success."""
    now = now or utc_now()
    state = get_app_setting(db_session, key, {}) or {}
    if not isinstance(state, dict):
        state = {}
    state["last_run_at"] = format_utc(now)
    state["last_run_status"] = "success" if succeeded else "failed"
    if succeeded:
        state["last_success_at"] = format_utc(now)
        state.update(on_success)
    set_app_setting(db_session, key, state)
    return state
