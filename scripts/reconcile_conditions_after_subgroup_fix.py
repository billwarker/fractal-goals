#!/usr/bin/env python3
"""Re-evaluate activity-threshold goals now that group links reach subgroups (dry run by default).

Until planning/inheritance-and-flowtree-time-2026-12.md (Phase 2), completion conditions matched a goal's
linked groups to an activity's exact group, so a goal linked to "Push" didn't count "Push > Horizontal".
They now count it, as the Goals list always did, which can complete a goal (or, rarely, move its completion
date). This reconciles every live activity-threshold goal through goal_condition_service.apply_evaluation in
one transaction per fractal and lists what changed. Without --apply every transaction is rolled back.
Prints Markdown, or JSON with --json.
"""

import argparse
import json
from pathlib import Path
import sys

PROJECT_ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(PROJECT_ROOT))

from sqlalchemy.orm import sessionmaker  # noqa: E402

import models  # noqa: E402
from models import Goal  # noqa: E402
from services._completion_context import _emit_pending_events  # noqa: E402
from services.goal_condition_service import (  # noqa: E402
    COMPLETION_CONDITION_ACTIVITY_THRESHOLD, apply_evaluation, evaluate_goal_condition,
)
from services.goal_loading import load_fractal_goals_for_serialization  # noqa: E402

TRIGGER = 'subgroup_reach_backfill'


def reconcile_root(db_session, root_id):
    goals_by_id = load_fractal_goals_for_serialization(db_session, root_id)
    pending_events = []
    changes = []
    for goal in sorted(goals_by_id.values(), key=lambda row: row.id):
        if goal.completion_condition != COMPLETION_CONDITION_ACTIVITY_THRESHOLD:
            continue
        evaluation = evaluate_goal_condition(db_session, goal, goals_by_id, honor_decline=True)
        outcome = apply_evaluation(db_session, goal, evaluation, pending_events, trigger=TRIGGER)
        if outcome:
            changes.append({'root_id': root_id, 'goal_id': goal.id, 'goal_name': goal.name, 'outcome': outcome})
    return changes, pending_events


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument('--apply', action='store_true', help='commit the changes (default: roll back)')
    parser.add_argument('--json', action='store_true', help='print JSON instead of Markdown')
    args = parser.parse_args()

    Session = sessionmaker(bind=models.get_engine())
    with Session() as db_session:
        root_ids = [root_id for (root_id,) in db_session.query(Goal.root_id).filter(
            Goal.deleted_at.is_(None), Goal.completion_condition == COMPLETION_CONDITION_ACTIVITY_THRESHOLD,
        ).distinct().all()]
    changes = []
    for root_id in sorted(root_ids):
        with Session() as db_session:
            root_changes, pending_events = reconcile_root(db_session, root_id)
            changes.extend(root_changes)
            if args.apply and root_changes:
                db_session.commit()
                _emit_pending_events(pending_events)
            else:
                db_session.rollback()

    if args.json:
        print(json.dumps(changes, indent=2))
    elif not changes:
        print('No activity-threshold goal changes.')
    else:
        verb = 'Changed' if args.apply else 'Would change (dry run; rerun with --apply)'
        print(f'# {verb}: {len(changes)} goals\n')
        for change in changes:
            print(f"- **{change['goal_name']}** (`{change['goal_id']}`, fractal `{change['root_id']}`): {change['outcome']}")
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
