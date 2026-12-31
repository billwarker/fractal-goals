"""Which activity groups a goal's group link reaches: the linked group and every live subgroup.

`services/effective_goal_activities.py` is the reference: a goal linked to a group tracks the activities
of that group and of all its live subgroups, walking only through live groups. Every read that matches
activities to goals through groups (timeline, heatmap, conditions, metrics, history, notes) uses these
helpers, so "Push" reaches "Push > Horizontal" everywhere the Goals list says it does.
"""
from sqlalchemy import select
from sqlalchemy.orm import aliased

from models import ActivityGroup


def load_group_parents(db_session, root_id) -> dict[str, str | None]:
    """Each live activity group of the fractal and its parent, in one query."""
    return dict(db_session.execute(
        select(ActivityGroup.id, ActivityGroup.parent_id).where(
            ActivityGroup.root_id == root_id, ActivityGroup.deleted_at.is_(None),
        )
    ).all())


def group_lineage_ids(parents, group_id) -> set[str]:
    """The group and its live ancestors: every group whose link reaches an activity in `group_id`."""
    lineage = set()
    current = group_id
    while current in parents and current not in lineage:
        lineage.add(current)
        current = parents[current]
    return lineage


def group_subtree_ids(parents, group_ids) -> set[str]:
    """The live groups among `group_ids` and all their live descendants."""
    children = {}
    for group_id, parent_id in parents.items():
        children.setdefault(parent_id, []).append(group_id)
    reached = set()
    queue = [group_id for group_id in group_ids if group_id in parents]
    while queue:
        current = queue.pop()
        if current in reached:
            continue
        reached.add(current)
        queue.extend(children.get(current, []))
    return reached


def activity_group_closure_cte(root_id, name='activity_group_closure'):
    """(group_id, ancestor_id) for each live group of the fractal with itself and each live ancestor.

    Join `ancestor_id` to a goal's linked group and `group_id` to an activity's group to ask whether the
    link reaches the activity.
    """
    closure = select(
        ActivityGroup.id.label('group_id'),
        ActivityGroup.id.label('ancestor_id'),
        ActivityGroup.parent_id.label('next_id'),
    ).where(
        ActivityGroup.root_id == root_id, ActivityGroup.deleted_at.is_(None),
    ).cte(name, recursive=True)
    parent = aliased(ActivityGroup)
    # UNION (not ALL) so a malformed cycle ends instead of recursing forever.
    return closure.union(
        select(closure.c.group_id, parent.id, parent.parent_id).join(
            parent, parent.id == closure.c.next_id,
        ).where(parent.root_id == root_id, parent.deleted_at.is_(None))
    )


