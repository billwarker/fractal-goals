"""Goal create/get/update/delete (fractal + global).

Mixin for GoalService (audit P1-7). Instance methods; cross-method calls use
`self.<method>(...)` and resolve through the composed GoalService instance.
"""

from typing import TYPE_CHECKING

from sqlalchemy.orm import Session, selectinload

from models import Goal, GoalLevel, Session, get_goal_by_id, session_goals
from services.activity_association_service import ActivityAssociationService
from services.events import event_bus, Event, Events
from services.goal_activity_group_links import reconcile_group_link_conditions
from services.goal_domain_rules import should_inherit_parent_activities
from services.goal_loading import goal_serializer_load_options
from services.goal_review_rules import attach_last_review_dates
from services.goal_sequence_service import GoalSequenceService
from services.media_service import MediaService
from services.payload_normalizers import normalize_goal_payload, normalize_id_list
from services.quota_service import QuotaService
from services.service_types import JsonDict, ServiceResult
from services.storage_common import StorageError

from services._goal_service_common import resolve_level_id, session_goal_insert_values
from services.client_ids import new_id



class _CreateRejected(Exception):
    """Undoes a create part way through (its savepoint), carrying the answer for the caller."""

    def __init__(self, error, status):
        super().__init__(str(error))
        self.error = error
        self.status = status


class _GoalCrudMixin:
    db_session: Session  # Provided by GoalService.

    if TYPE_CHECKING:
        # Provided by _GoalHelpersMixin in the composed GoalService.
        def _apply_completion_fields(self, goal, data, pending_events) -> tuple[str | dict, int] | None: ...
        def _associate_goal_with_activity(self, goal_id, activity_id) -> None: ...

    def create_global_goal(self, current_user_id, data) -> ServiceResult[Goal]:
        data = normalize_goal_payload(data)
        quota_service = QuotaService(self.db_session)
        _, quota_error, quota_status = quota_service.check_available(current_user_id, "goals")
        if quota_error:
            return None, quota_error, quota_status
        _, storage_error, storage_status = quota_service.check_storage_available(
            current_user_id,
            QuotaService._payload_size(
                data.get('name'), data.get('description'),
                data.get('condition'), data.get('progress_settings'),
            ),
        )
        if storage_error:
            return None, storage_error, storage_status
        if not data.get('parent_id'):
            _, quota_error, quota_status = quota_service.check_available(current_user_id, "fractals")
            if quota_error:
                return None, quota_error, quota_status

        parent = None
        parent_id = data.get('parent_id')
        if parent_id:
            parent = get_goal_by_id(self.db_session, parent_id)
            if not parent:
                return None, f"Parent not found: {parent_id}", 404
            if not self._authorize_goal_access(current_user_id, parent):
                return None, "Parent not found or access denied", 404

        target_root_id = parent.root_id or parent.id if parent else None
        activity_definition_id = data.get('activity_definition_id')
        activity = None
        if activity_definition_id and not target_root_id:
            return None, "Activity association requires a parent goal within a fractal", 400
        if activity_definition_id and target_root_id:
            activity, activity_error = self._get_activity_for_goal_association(target_root_id, activity_definition_id)
            if activity_error:
                return None, *activity_error

        session_id = data.get('session_id')
        linked_session = None
        if session_id:
            linked_session = self.db_session.query(Session).filter(
                Session.id == session_id,
                Session.deleted_at.is_(None),
            ).first()
            if not linked_session or (target_root_id and linked_session.root_id != target_root_id):
                return None, "Session not found in this fractal", 400

        deadline, deadline_error = self._parse_deadline(data.get('deadline'))
        if deadline_error:
            return None, deadline_error, 400
        if not target_root_id and data.get('completion_condition') == 'activity_threshold':
            return None, "A new fractal has no activities to complete on yet", 400
        completion_error = self._validate_completion_payload(target_root_id, data) if target_root_id else None
        if completion_error:
            return None, *completion_error

        level_id = resolve_level_id(self.db_session, data.get('type'))
        if not level_id:
            return None, "Invalid goal type", 400
        level_obj = self.db_session.query(GoalLevel).filter_by(id=level_id).first() if level_id else None

        if parent:
            monotonicity_error = self._validate_ancestor_rank_monotonicity(level_obj, parent)
            if monotonicity_error:
                return None, monotonicity_error, 400

        goal_defaults = Goal(parent_id=parent_id)
        goal_defaults.level = level_obj
        inherit_parent_activities = should_inherit_parent_activities(
            goal_defaults,
            parent,
            explicit_value=data.get('inherit_parent_activities'),
        )

        with self.db_session.begin_nested():
            new_goal = Goal(
                id=new_id(Goal),
                level_id=level_id,
                icon=data.get('icon'),
                name=data['name'],
                description=data.get('description', ''),
                deadline=deadline,
                completed=False,
                inherit_parent_activities=inherit_parent_activities,
                parent_id=parent_id,
                owner_id=parent.owner_id if parent else current_user_id,
            )

            if parent:
                parent.row_version += 1
                current = parent
                while current.parent_id:
                    current = get_goal_by_id(self.db_session, current.parent_id)
                new_goal.root_id = current.id

            self.db_session.add(new_goal)
            self.db_session.flush()

            if not parent:
                new_goal.root_id = new_goal.id

            completion_error = self._apply_completion_fields(new_goal, data, [])
            if completion_error:
                return None, *completion_error

            if activity:
                self._associate_goal_with_activity(new_goal.id, activity.id)

            if linked_session:
                self.db_session.execute(session_goals.insert().values(
                    **session_goal_insert_values(
                        self.db_session,
                        linked_session.id,
                        new_goal.id,
                        data.get('type', 'Goal'),
                        'manual',
                    )
                ))

        self.db_session.commit()
        self.db_session.refresh(new_goal)
        event_bus.emit(Event(Events.GOAL_CREATED, {
            'goal_id': new_goal.id,
            'goal_name': new_goal.name,
            'goal_type': data.get('type', 'Goal'),
            'parent_id': new_goal.parent_id,
            'root_id': new_goal.root_id,
        }, source='goal_service.create_global_goal'))
        return new_goal, None, 201

    def create_fractal_goal(
        self,
        root_id,
        current_user_id,
        data,
        *,
        commit=True,
        pending_events=None,
    ) -> ServiceResult[Goal]:
        """Create a goal with whatever it names (condition, activities, groups, sequence): all of it or none."""
        link_events: list = []
        new_goal, error, status = self.create_fractal_goal_record(
            root_id, current_user_id, data, pending_events=link_events,
        )
        if error:
            return None, error, status

        event = Event(Events.GOAL_CREATED, {
            'goal_id': new_goal.id,
            'goal_name': new_goal.name,
            'goal_type': data.get('type', 'Goal'),
            'parent_id': new_goal.parent_id,
            'root_id': new_goal.root_id,
        }, source='goal_service.create_fractal_goal')
        if commit:
            self.db_session.commit()
            self.db_session.refresh(new_goal)
        self._dispatch_events([event, *link_events], None if commit else (
            pending_events if pending_events is not None else []
        ))
        return new_goal, None, 201

    def create_fractal_goal_record(
        self, root_id, current_user_id, data, *, pending_events=None,
    ) -> ServiceResult[Goal]:
        pending_events = pending_events if pending_events is not None else []
        data = normalize_goal_payload(data)
        _, error = self._validate_owned_root(root_id, current_user_id)
        if error:
            return None, *error

        quota_service = QuotaService(self.db_session)
        _, quota_error, quota_status = quota_service.check_available(current_user_id, "goals")
        if quota_error:
            return None, quota_error, quota_status
        _, storage_error, storage_status = quota_service.check_storage_available(
            current_user_id,
            QuotaService._payload_size(
                data.get('name'), data.get('description'),
                data.get('condition'), data.get('progress_settings'),
            ),
        )
        if storage_error:
            return None, storage_error, storage_status

        activity_definition_id = data.get('activity_definition_id')
        activity = None
        if activity_definition_id:
            activity, activity_error = self._get_activity_for_goal_association(root_id, activity_definition_id)
            if activity_error:
                return None, *activity_error

        session_id = data.get('session_id')
        linked_session = None
        if session_id:
            linked_session = self.db_session.query(Session).filter(
                Session.id == session_id,
                Session.root_id == root_id,
                Session.deleted_at.is_(None),
            ).first()
            if not linked_session:
                return None, "Session not found in this fractal", 400

        deadline, deadline_error = self._parse_deadline(data.get('deadline'))
        if deadline_error:
            return None, deadline_error, 400
        completion_error = self._validate_completion_payload(root_id, data)
        if completion_error:
            return None, *completion_error

        level_id = resolve_level_id(self.db_session, data.get('type'))
        if not level_id:
            return None, "Invalid goal type", 400
        level_obj = self.db_session.query(GoalLevel).filter_by(id=level_id).first() if level_id else None

        description_error = self._validate_description_required(level_obj, data.get('description'))
        if description_error:
            return None, {"error": description_error, "field": "description", "code": "description_required"}, 400

        parent_id = data.get('parent_id')
        parent_goal = None
        activity_ids = normalize_id_list(data.get('activity_ids') or [])
        group_ids = normalize_id_list(data.get('group_ids') or [])
        sequence = data.get('sequence')
        if sequence and not parent_id:
            return None, {"error": "A sequence needs a parent goal", "field": "sequence", "code": "sequence_invalid"}, 400
        if activity_ids or group_ids:
            # Lock order: fractal, parent, activities. Link writes queue on the fractal (lock_root).
            self.db_session.query(Goal.id).filter(Goal.id == root_id).with_for_update(key_share=True).one()
        if parent_id:
            # Locked: its row version moves below, so a second device's create waits instead of failing.
            # FOR NO KEY UPDATE (key_share): creates still queue on the parent, but the KEY SHARE locks that
            # rows referencing it take (the new goal, its event log, its sync change) don't wait on this lock,
            # which with FOR UPDATE let two creates deadlock on the same parent.
            parent_goal = self.db_session.query(Goal).options(
                selectinload(Goal.level)
            ).filter_by(
                id=parent_id,
                root_id=root_id,
                deleted_at=None,
            ).with_for_update(of=Goal, key_share=True).populate_existing().first()
            if not parent_goal:
                return None, "Parent goal not found in this fractal.", 400
            parent_capacity_error = self._validate_parent_capacity(
                parent_goal,
                error_prefix="Cannot create goal: Parent level",
            )
            if parent_capacity_error:
                return None, {"error": parent_capacity_error, "field": "parent_id", "code": "parent_full"}, 400

            monotonicity_error = self._validate_ancestor_rank_monotonicity(level_obj, parent_goal)
            if monotonicity_error:
                return None, monotonicity_error, 400

        goal_defaults = Goal(parent_id=parent_id)
        goal_defaults.level = level_obj
        inherit_parent_activities = should_inherit_parent_activities(
            goal_defaults,
            parent_goal if parent_id else None,
            explicit_value=data.get('inherit_parent_activities'),
        )

        try:
            with self.db_session.begin_nested():
                new_goal = Goal(
                    id=new_id(Goal),
                    name=data['name'],
                    icon=data.get('icon'),
                    description=data.get('description', ''),
                    level_id=level_id,
                    parent_id=parent_id,
                    deadline=deadline,
                    completed=False,
                    inherit_parent_activities=inherit_parent_activities,
                    track_activities=data.get('track_activities', True),
                    root_id=root_id,
                    owner_id=current_user_id,
                )
                if parent_goal:
                    parent_goal.row_version += 1
                self.db_session.add(new_goal)
                self.db_session.flush()

                # Links first: the condition then adds its own activity only if they don't cover it.
                links_error = self._link_new_goal(root_id, new_goal, activity_ids, group_ids, pending_events)
                if links_error:
                    raise _CreateRejected(*links_error)
                completion_error = self._apply_completion_fields(new_goal, data, [])
                if completion_error:
                    raise _CreateRejected(*completion_error)

                if activity:
                    self._associate_goal_with_activity(new_goal.id, activity.id)

                if linked_session:
                    self.db_session.execute(session_goals.insert().values(
                        **session_goal_insert_values(
                            self.db_session,
                            linked_session.id,
                            new_goal.id,
                            data.get('type', 'Goal'),
                            'manual',
                        )
                    ))

                if sequence:
                    sequence_error = GoalSequenceService(self.db_session).place_new_goal(
                        root_id, current_user_id, new_goal, sequence, pending_events,
                    )
                    if sequence_error:
                        raise _CreateRejected(
                            {"error": sequence_error, "field": "sequence", "code": "sequence_invalid"}, 400,
                        )
        except _CreateRejected as rejected:
            # The savepoint is undone, so nothing of the goal is left in a caller's transaction either.
            pending_events.clear()
            return None, rejected.error, rejected.status

        return new_goal, None, 201

    def _link_new_goal(self, root_id, goal, activity_ids, group_ids, pending_events) -> tuple[JsonDict, int] | None:
        if not activity_ids and not group_ids:
            return None
        links = ActivityAssociationService(self.db_session)
        unknown = links.unknown_association_ids(root_id, activity_ids, group_ids)
        if unknown:
            what = 'activities' if unknown == 'activity_ids' else 'activity groups'
            return {
                "error": f"Some of the chosen {what} no longer exist. Remove them and try again.",
                "field": unknown, "code": "association_not_found",
            }, 400
        links.write_goal_associations(root_id, goal, activity_ids, group_ids)
        if group_ids and goal.parent_id:
            # Evidence rolls up. The new goal itself is left for the user to confirm (pending_completion).
            reconcile_group_link_conditions(self.db_session, root_id, {goal.parent_id}, pending_events)
        return None

    def get_fractal_goal(self, root_id, goal_id, current_user_id, *, include_children=True) -> ServiceResult[Goal]:
        _, error = self._validate_owned_root(root_id, current_user_id)
        if error:
            return None, *error

        if include_children:
            goal = self._load_fractal_goals_for_serialization(root_id).get(goal_id)
            if not goal:
                return None, "Goal not found", 404
            return goal, None, 200

        goal = self.db_session.query(Goal).options(
            *goal_serializer_load_options()
        ).filter(
            Goal.id == goal_id,
            Goal.deleted_at.is_(None),
        ).first()
        if not goal or goal.root_id != root_id:
            return None, "Goal not found", 404
        attach_last_review_dates(self.db_session, [goal])
        return goal, None, 200

    def get_global_goal(self, goal_id, current_user_id) -> ServiceResult[Goal]:
        goal, error = self._get_authorized_goal(goal_id, current_user_id)
        if error:
            return None, *error
        return goal, None, 200

    def update_fractal_goal(
        self, root_id, goal_id, current_user_id, data, *, commit=True, pending_events=None,
    ) -> ServiceResult[Goal]:
        data = normalize_goal_payload(data, partial=True)
        _, error = self._validate_owned_root(root_id, current_user_id)
        if error:
            return None, *error

        goal = get_goal_by_id(self.db_session, goal_id)
        if not goal:
            return None, "Goal not found", 404
        if goal.root_id != root_id:
            return None, "Goal not found in this fractal", 404

        condition_events = []
        goal, update_error = self._apply_goal_updates(
            goal,
            data,
            root_id=root_id,
            allow_parent_update=True,
            allow_extended_fields=True,
            pending_events=condition_events,
        )
        if update_error:
            return None, *update_error
        if data.get('attachments') is not None:
            media = MediaService(self.db_session)
            try:
                media.replace_goal_attachments(goal, media.validate_attachments(root_id, current_user_id, data['attachments']))
            except StorageError as exc:
                self.db_session.rollback()
                return None, str(exc), exc.status

        if commit:
            self.db_session.commit()
            self.db_session.refresh(goal)
        if 'attachments' in data:
            _ = goal.attachments  # Load them so the response shows what was saved.
        event = Event(Events.GOAL_UPDATED, {
            'goal_id': goal.id,
            'goal_name': goal.name,
            'root_id': goal.root_id or goal.id,
            'updated_fields': list(data.keys()),
        }, source='goal_service.update_fractal_goal')
        self._dispatch_events([event, *condition_events], pending_events)
        return goal, None, 200

    def update_global_goal(
        self, goal_id, current_user_id, data, *, commit=True, pending_events=None,
    ) -> ServiceResult[Goal]:
        data = normalize_goal_payload(data, partial=True)
        goal, error = self._get_authorized_goal(goal_id, current_user_id)
        if error:
            return None, *error

        root_id = goal.root_id or goal.id
        condition_events = []
        goal, update_error = self._apply_goal_updates(
            goal,
            data,
            root_id=root_id,
            allow_parent_update=False,
            allow_extended_fields=False,
            pending_events=condition_events,
        )
        if update_error:
            return None, *update_error

        if commit:
            self.db_session.commit()
            self.db_session.refresh(goal)
        event = Event(Events.GOAL_UPDATED, {
            'goal_id': goal.id,
            'goal_name': goal.name,
            'root_id': goal.root_id or goal.id,
            'updated_fields': list(data.keys()),
        }, source='goal_service.update_global_goal')
        self._dispatch_events([event, *condition_events], pending_events)
        return goal, None, 200

    @staticmethod
    def _dispatch_events(events, pending_events):
        if pending_events is None:
            for event in events:
                event_bus.emit(event)
        else:
            pending_events.extend(events)

    def delete_global_goal(self, goal_id, current_user_id) -> ServiceResult[JsonDict]:
        goal, error = self._get_authorized_goal(goal_id, current_user_id)
        if error:
            return None, *error

        is_root = goal.parent_id is None
        goal_name = goal.name
        root_id = goal.root_id or goal.id

        if is_root:
            _, error, status = self.delete_fractal(goal_id, current_user_id)
            if error:
                return None, error, status
        else:
            _, error, status = self.delete_fractal_goal(root_id, goal_id, current_user_id, emit_event=False)
            if error:
                return None, error, status

        event_bus.emit(Event(Events.GOAL_DELETED, {
            'goal_id': goal_id,
            'goal_name': goal_name,
            'root_id': root_id,
            'was_root': is_root,
        }, source='goal_service.delete_global_goal'))

        return {
            "goal_id": goal_id,
            "goal_name": goal_name,
            "root_id": root_id,
            "is_root": is_root,
        }, None, 200
