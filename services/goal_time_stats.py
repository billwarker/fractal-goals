"""Activity time per goal for the whole fractal, in one bounded pass: the FlowTree's sibling time split and
edge details (planning/inheritance-and-flowtree-time-2026-12.md, Phase 3).

Attribution is the evidence rule (services/instance_goal_evidence.py): a completed activity instance counts
for every goal its activity is effective for (direct and group links, subgroups included, rolled up to every
ancestor; services/effective_goal_activities.py) and for each goal it is linked to one-off, with that goal's
ancestors, wherever the goal could receive contribution then (goal_contribution.resolve_contribution_goal).
An instance counts once per goal and in full for each: siblings that share it each count it all, so their
shares are of the siblings' summed time, not of the parent's.

Seconds: an instance's recorded duration. Circuit members have none (the run owns the clock), so each takes
an equal part of its run's duration, and a circuit's time isn't multiplied by its member count.
`last_activity_at` ignores the window: the goal's newest activity, timed as the goal timeline times it.
"""
from collections import defaultdict
from datetime import datetime, timedelta, timezone

from sqlalchemy import func, select, union

from models import (
    ActivityInstance, CircuitRound, CircuitRoundMember, CircuitRun, CircuitRunSlot, Session, validate_root_goal,
)
from services._serialize_common import format_utc
from services.effective_goal_activities import resolve_effective_goals_by_activity
from services.goal_contribution import as_utc_datetime, resolve_contribution_goal
from services.goal_loading import load_fractal_goals_for_serialization
from services.instance_goal_evidence import load_instance_goal_ids, resolve_instance_goals
from services.service_types import JsonDict, ServiceResult

MAX_WINDOW_DAYS = 3650


def parse_window_days(raw):
    """Days as an int in 1..MAX_WINDOW_DAYS, or None for all time ('all', missing or unreadable)."""
    if raw in (None, '', 'all'):
        return None
    try:
        return max(1, min(int(raw), MAX_WINDOW_DAYS))
    except (TypeError, ValueError):
        return None


class GoalTimeStatsService:
    def __init__(self, db_session):
        self.db_session = db_session

    def _circuit_member_seconds(self, root_id) -> dict[str, float]:
        """Each circuit member instance's equal part of its run's duration."""
        slot_members = select(CircuitRunSlot.circuit_run_id.label('run_id'), CircuitRunSlot.activity_instance_id.label('instance_id')).where(
            CircuitRunSlot.activity_instance_id.is_not(None),
        )
        round_members = select(CircuitRound.circuit_run_id.label('run_id'), CircuitRoundMember.activity_instance_id.label('instance_id')).join(
            CircuitRound, CircuitRound.id == CircuitRoundMember.circuit_round_id,
        ).where(CircuitRoundMember.activity_instance_id.is_not(None))
        members = union(slot_members, round_members).subquery()
        rows = self.db_session.execute(
            select(CircuitRun.id, CircuitRun.duration_seconds, members.c.instance_id).join(
                members, members.c.run_id == CircuitRun.id,
            ).where(CircuitRun.root_id == root_id, CircuitRun.duration_seconds.is_not(None))
        ).all()
        by_run = defaultdict(set)
        durations = {}
        for run_id, duration, instance_id in rows:
            by_run[run_id].add(instance_id)
            durations[run_id] = duration
        return {
            instance_id: durations[run_id] / len(instance_ids)
            for run_id, instance_ids in by_run.items() for instance_id in instance_ids
        }

    def get_time_stats(self, root_id, current_user_id, days=None) -> ServiceResult[JsonDict]:
        root = validate_root_goal(self.db_session, root_id, owner_id=current_user_id)
        if not root:
            return None, "Fractal not found or access denied", 404
        cutoff = datetime.now(timezone.utc) - timedelta(days=days) if days else None

        # The goal timeline's time for an activity entry (services/goal_evidence_query.py).
        occurred = func.coalesce(ActivityInstance.time_stop, ActivityInstance.time_start, ActivityInstance.created_at)
        rows = self.db_session.execute(
            select(
                ActivityInstance.id, ActivityInstance.activity_definition_id, ActivityInstance.duration_seconds,
                ActivityInstance.time_start, ActivityInstance.created_at, occurred.label('occurred_at'),
            ).join(Session, Session.id == ActivityInstance.session_id, isouter=True).where(
                ActivityInstance.root_id == root_id,
                ActivityInstance.deleted_at.is_(None),
                ActivityInstance.completed.is_(True),
                ActivityInstance.activity_definition_id.is_not(None),
                ActivityInstance.session_id.is_(None) | Session.deleted_at.is_(None),
            )
        ).all()
        goals_by_id = load_fractal_goals_for_serialization(
            self.db_session, root_id, include_group_activities=True, with_review_dates=False,
        )
        effective = resolve_effective_goals_by_activity(goals_by_id, {row.activity_definition_id for row in rows})
        links = load_instance_goal_ids(self.db_session, root_id, instance_ids={row.id for row in rows}) if rows else {}
        circuit_seconds = self._circuit_member_seconds(root_id) if rows else {}

        stats = {}
        for row in rows:
            # Contribution and goal lifetime follow the instance's start, as the timeline's do.
            started = row.time_start or row.created_at
            seconds = float(row.duration_seconds or 0) or circuit_seconds.get(row.id, 0.0)
            occurred_at = as_utc_datetime(row.occurred_at)
            in_window = cutoff is None or (occurred_at is not None and occurred_at >= cutoff)
            goals = resolve_instance_goals(row.id, effective.get(str(row.activity_definition_id), []), links, goals_by_id, started)
            for goal in goals:
                if resolve_contribution_goal(goal, started) is None:
                    continue
                entry = stats.setdefault(goal.id, {'seconds': 0.0, 'instance_count': 0, 'last_activity_at': None})
                if in_window:
                    entry['seconds'] += seconds
                    entry['instance_count'] += 1
                if occurred_at and (entry['last_activity_at'] is None or occurred_at > entry['last_activity_at']):
                    entry['last_activity_at'] = occurred_at

        return {
            'window_days': days,
            'cutoff': format_utc(cutoff) if cutoff else None,
            'goals': {
                goal_id: {
                    'seconds': round(entry['seconds']),
                    'instance_count': entry['instance_count'],
                    'last_activity_at': format_utc(entry['last_activity_at']) if entry['last_activity_at'] else None,
                }
                for goal_id, entry in sorted(stats.items())
            },
        }, None, 200
