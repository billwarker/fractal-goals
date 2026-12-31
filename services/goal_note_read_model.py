"""Ordered candidates and scope projection for bulk goal-note reads."""

from sqlalchemy import select
from sqlalchemy.orm import joinedload, selectinload, noload
from models import (
    ActivityDefinition, Goal, Note, Session, activity_goal_associations, goal_activity_group_associations,
)
from services.goal_activity_scope_sql import group_subtree_ids, load_group_parents


def load_root_goal_notes(db_session, root_id, *, include_attachments=True):
    """Ordered candidates for bulk projection through get_goal_notes."""
    return (
        db_session.query(Note)
        .filter(
            Note.root_id == root_id,
            Note.deleted_at.is_(None),
            Note.context_type.in_(("goal", "activity_instance")),
        )
        .options(
            *(() if include_attachments else (noload(Note.attachments),)),
            joinedload(Note.session).joinedload(Session.template),
            joinedload(Note.goal),
            joinedload(Note.activity_definition),
            joinedload(Note.activity_instance),
        )
        .order_by(Note.created_at.desc())
        .all()
    )


def load_goal_activity_starts(db_session, root_id, goal_ids):
    """Activities linked to the goals, directly or through a group, and when each starts counting.

    An activity's notes belong to a goal from the goal's creation, as its Timeline evidence does; with
    several linking goals the earliest applies. None means the goal has no creation date to compare.
    """
    starts = {}

    def add(activity_id, created_at):
        known = starts.get(activity_id, created_at)
        starts[activity_id] = None if known is None or created_at is None else min(known, created_at)

    direct, grouped = activity_goal_associations, goal_activity_group_associations
    for activity_id, created_at in db_session.execute(
        select(direct.c.activity_id, Goal.created_at).join(Goal, Goal.id == direct.c.goal_id).where(
            direct.c.goal_id.in_(goal_ids), direct.c.deleted_at.is_(None), Goal.root_id == root_id,
        )
    ):
        add(activity_id, created_at)

    group_links = db_session.execute(
        select(grouped.c.activity_group_id, Goal.created_at).join(Goal, Goal.id == grouped.c.goal_id).where(
            grouped.c.goal_id.in_(goal_ids), grouped.c.deleted_at.is_(None), Goal.root_id == root_id,
        )
    ).all()
    if not group_links:
        return starts
    # Linked groups reach their live subgroups too (goal_activity_scope_sql).
    parents = load_group_parents(db_session, root_id)
    reached = [(group_subtree_ids(parents, {group_id}), created_at) for group_id, created_at in group_links]
    for activity_id, activity_group_id in db_session.execute(
        select(ActivityDefinition.id, ActivityDefinition.group_id).where(
            ActivityDefinition.root_id == root_id,
            ActivityDefinition.group_id.in_(set().union(*(group_ids for group_ids, _ in reached))),
            ActivityDefinition.deleted_at.is_(None),
        )
    ):
        for group_ids, created_at in reached:
            if activity_group_id in group_ids:
                add(activity_id, created_at)
    return starts


def filter_goal_notes(
    notes,
    root_id,
    goal_ids,
    activity_starts,
    include_goal_notes,
    include_activity_instance_notes,
):
    goal_ids = set(goal_ids)

    def since_start(note, activity_id):
        if activity_id not in activity_starts:
            return False
        started_at = activity_starts[activity_id]
        return started_at is None or note.created_at >= started_at

    def included(note):
        if note.root_id != root_id or note.deleted_at is not None:
            return False
        if note.context_type == "goal":
            return include_goal_notes and note.goal_id in goal_ids
        if (
            note.context_type != "activity_instance"
            or not include_activity_instance_notes
        ):
            return False
        instance = note.activity_instance
        return note.goal_id in goal_ids or (
            instance is not None
            and instance.root_id == root_id
            and instance.deleted_at is None
            and (
                since_start(note, instance.activity_definition_id)
                # Ad hoc links from the session goal hierarchy carry their notes too.
                or not goal_ids.isdisjoint(instance.associated_goal_ids or ())
            )
        )

    return [note for note in notes if included(note)]


def goal_note_load_options():
    return (
        joinedload(Note.session).joinedload(Session.template),
        joinedload(Note.goal),
        joinedload(Note.activity_definition),
        # serialize_note reads the noted set's position; batch it rather than one load per set note.
        selectinload(Note.activity_set),
    )
