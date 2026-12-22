"""Deleting a goal, what it would take, and undoing it.

Mixin for GoalService (audit P1-7). Instance methods; cross-method calls use
`self.<method>(...)` and resolve through the composed GoalService instance.
"""
from datetime import datetime, timedelta, timezone
from typing import TYPE_CHECKING, Any

from models import (
    COMPLETION_CONDITION_ACTIVITY_THRESHOLD, COMPLETION_CONDITION_CHILDREN, ActivityDefinition, Goal, GoalDeletion,
    Note, activity_goal_associations, get_goal_by_id,
)
from services._completion_context import _emit_pending_events
from services.events import event_bus, Event, Events
from services.goal_activity_group_links import current_group_ids, group_names, reconcile_group_link_conditions
from services.goal_condition_service import children_condition_met
from services.goal_sequence_service import (
    is_paused_for_sequence, leave_track, next_step, return_to_track, track_steps,
)
from services.note_ownership import count_owned_notes, owned_notes_query
from services.quota_service import QuotaService
from services.service_types import JsonDict, ServiceResult

RESTORE_WINDOW = timedelta(hours=24)


def _coded(message, code, **extra) -> JsonDict:
    return {'error': message, 'code': code, **extra}


class _GoalDeletionMixin:
    db_session: Any  # provided by the composed GoalService

    if TYPE_CHECKING:
        # Provided by _GoalHelpersMixin in the composed GoalService.
        def _soft_delete_goal_subtree(self, goal: Goal, deleted_at: datetime) -> list[Goal]: ...
        def _validate_owned_root(self, root_id, current_user_id) -> Any: ...
        def _validate_parent_capacity(self, parent_goal, *, error_prefix) -> str | None: ...
        def goal_subtree_ids(self, goal: Goal) -> list[str]: ...

    def _deletable_goal(self, root_id, goal_id, current_user_id) -> ServiceResult[Any]:
        _, error = self._validate_owned_root(root_id, current_user_id)
        if error:
            return None, *error
        goal = get_goal_by_id(self.db_session, goal_id)
        if not goal:
            return None, "Goal not found", 404
        if goal.root_id != root_id:
            return None, "Goal not found in this fractal", 404
        if goal.id == root_id or goal.parent_id is None:
            # Deleting a fractal also takes its sessions, activities and the rest (delete_fractal).
            return None, _coded(
                "This is the fractal's main goal. Delete the fractal itself to remove it.", 'root_goal_delete',
            ), 409
        return goal, None, 200

    def _lock_parent_of(self, goal) -> Any:
        return self.db_session.query(Goal).filter(
            Goal.id == goal.parent_id,
        ).with_for_update(key_share=True).populate_existing().first()

    def get_delete_preview(self, root_id, goal_id, current_user_id) -> ServiceResult[JsonDict]:
        """What deleting this goal would take, for the confirmation screen."""
        goal, error, status = self._deletable_goal(root_id, goal_id, current_user_id)
        if goal is None:
            return None, error, status
        subtree_ids = self.goal_subtree_ids(goal)
        activities = self.db_session.query(ActivityDefinition.name).join(
            activity_goal_associations, activity_goal_associations.c.activity_id == ActivityDefinition.id,
        ).filter(
            activity_goal_associations.c.goal_id == goal.id,
            activity_goal_associations.c.deleted_at.is_(None),
            ActivityDefinition.deleted_at.is_(None),
        ).order_by(ActivityDefinition.name).all()
        groups = group_names(self.db_session, current_group_ids(self.db_session, [goal.id]).get(goal.id, set()))
        # Only deleting the step that is running begins another.
        upcoming = None if goal.completed or goal.paused else next_step(self.db_session, goal)
        return {
            'goal_id': goal.id,
            'descendant_count': len(subtree_ids) - 1,
            'note_count': count_owned_notes(self.db_session, root_id, goal_ids=subtree_ids),
            'activity_names': [name for (name,) in activities],
            'activity_group_names': sorted(groups.values()),
            'has_activity_threshold': goal.completion_condition == COMPLETION_CONDITION_ACTIVITY_THRESHOLD,
            'sequence_position': goal.sequence_position if goal.sequence_track_id else None,
            'next_step': (
                {'id': upcoming.id, 'name': upcoming.name}
                if upcoming is not None and is_paused_for_sequence(upcoming) else None
            ),
        }, None, 200

    def delete_fractal_goal(
        self, root_id, goal_id, current_user_id, *, emit_event=True, begin_next=True,
    ) -> ServiceResult[JsonDict]:
        """Delete a goal and everything under it. The answer's `deletion_id` undoes it (restore_deletion)."""
        goal, error, status = self._deletable_goal(root_id, goal_id, current_user_id)
        if goal is None:
            return None, error, status

        parent: Any = self._lock_parent_of(goal)
        self.db_session.refresh(goal)
        if goal.deleted_at is not None:
            return None, "Goal not found", 404
        deleted_at = datetime.now(timezone.utc).replace(tzinfo=None)
        sequence = {
            'track_id': goal.sequence_track_id,
            'goal_ids': [step.id for step in track_steps(self.db_session, goal.sequence_track_id)],
        } if goal.sequence_track_id else None
        # Deleting the active step of a sequence begins the next one unless the user declines.
        pending_events: list = []
        leave_track(self.db_session, goal, pending_events, begin_next=begin_next)
        subtree = self._soft_delete_goal_subtree(goal, deleted_at)
        goal_ids = [item.id for item in subtree]
        # The goals' own notes, reviews and completion notes go with them.
        notes = owned_notes_query(self.db_session, root_id, goal_ids=goal_ids)
        note_ids = [note_id for (note_id,) in notes.with_entities(Note.id).all()] if notes is not None else []
        if note_ids:
            self.db_session.query(Note).filter(Note.id.in_(note_ids)).update(
                {Note.deleted_at: deleted_at}, synchronize_session=False,
            )
        deletion = GoalDeletion(
            root_id=root_id, goal_id=goal.id, user_id=current_user_id, deleted_at=deleted_at,
            goal_ids=goal_ids, note_ids=note_ids, sequence=sequence,
        )
        self.db_session.add(deletion)
        if parent is not None:
            parent.row_version += 1
        self.db_session.flush()
        # What was logged for the deleted goals no longer counts for the goals above.
        reconcile_group_link_conditions(
            self.db_session, root_id, {goal.parent_id}, pending_events, trigger='goal_deleted',
        )
        # Deleting the last open child meets the parent's "all children" rule: said, never done silently.
        confirmable = (
            parent is not None and parent.completion_condition == COMPLETION_CONDITION_CHILDREN
            and not parent.completed and not parent.paused and children_condition_met(self.db_session, parent)
        )
        payload = {
            'goal_id': goal.id, 'deletion_id': deletion.id, 'deleted_goal_count': len(goal_ids),
            'parent_ready_to_complete': {'id': parent.id, 'name': parent.name} if parent and confirmable else None,
        }
        self.db_session.commit()
        _emit_pending_events(pending_events)
        if emit_event:
            event_bus.emit(Event(Events.GOAL_DELETED, {
                'goal_id': goal.id,
                'goal_name': goal.name,
                'root_id': goal.root_id,
                'was_root': False,
            }, source='goal_service.delete_fractal_goal'))
        return payload, None, 200

    def restore_deletion(self, root_id, deletion_id, current_user_id) -> ServiceResult[JsonDict]:
        """Undo a deletion: exactly the goals and notes it took, back in their sequence if it is as it was left.

        Undoing twice answers the same as once.
        """
        _, error = self._validate_owned_root(root_id, current_user_id)
        if error:
            return None, *error
        deletion = self.db_session.query(GoalDeletion).filter_by(
            id=deletion_id, root_id=root_id, user_id=current_user_id,
        ).with_for_update().first()
        if deletion is None:
            return None, "Deletion not found", 404
        goal = self.db_session.get(Goal, deletion.goal_id)
        if deletion.restored_at is not None:
            in_sequence = deletion.sequence is None or goal.sequence_track_id == deletion.sequence['track_id']
            return {'goal_id': goal.id, 'restored_goal_count': len(deletion.goal_ids),
                    'sequence_restored': in_sequence}, None, 200
        now = datetime.now(timezone.utc).replace(tzinfo=None)
        if now - deletion.deleted_at > RESTORE_WINDOW:
            return None, _coded("It's too late to undo this deletion.", 'restore_expired'), 410

        parent = self._lock_parent_of(goal)
        if parent is None or parent.deleted_at is not None:
            return None, _coded(
                "The goal it was under has been deleted too. Restore that one first.", 'parent_deleted',
            ), 409
        capacity_error = self._validate_parent_capacity(parent, error_prefix="Cannot restore goal: Parent level")
        if capacity_error:
            return None, _coded(capacity_error, 'parent_full'), 409
        _, quota_error, quota_status = QuotaService(self.db_session).check_available(
            current_user_id, 'goals', len(deletion.goal_ids),
        )
        if quota_error:
            return None, quota_error, quota_status

        goals = self.db_session.query(Goal).filter(
            Goal.id.in_(deletion.goal_ids), Goal.root_id == root_id, Goal.deleted_at == deletion.deleted_at,
        ).all()
        for item in goals:
            item.deleted_at = None
        if deletion.note_ids:
            self.db_session.query(Note).filter(
                Note.id.in_(deletion.note_ids), Note.root_id == root_id, Note.deleted_at == deletion.deleted_at,
            ).update({Note.deleted_at: None}, synchronize_session=False)
        deletion.restored_at = now
        parent.row_version += 1
        self.db_session.flush()

        pending_events: list = []
        sequence_restored = True
        if deletion.sequence:
            sequence_restored = return_to_track(self.db_session, goal, deletion.sequence, pending_events)
        reconcile_group_link_conditions(
            self.db_session, root_id, {goal.id}, pending_events, trigger='goal_restored',
        )
        self.db_session.commit()
        _emit_pending_events(pending_events)
        event_bus.emit(Event(Events.GOAL_RESTORED, {
            'goal_id': goal.id, 'goal_name': goal.name, 'root_id': root_id,
        }, source='goal_service.restore_deletion'))
        return {'goal_id': goal.id, 'restored_goal_count': len(goals),
                'sequence_restored': sequence_restored}, None, 200
