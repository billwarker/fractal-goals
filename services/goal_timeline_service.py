from datetime import datetime, timezone
from services.goal_history_read_model import GoalHistoryReadModel
from services.instance_goal_evidence import instance_source_goal_ids, instance_contributes_to_goal
from services.goal_activity_heatmap import (
    aggregate_goal_days, local_day_bounds, parse_heatmap_options, utc_datetime,
)

from models import EventLog, Goal, GoalLevel, validate_root_goal
from services.goal_loading import load_fractal_goals_for_serialization
from services.goal_type_utils import get_canonical_goal_type
from services.serializers import (
    calculate_smart_status,
    format_utc,
    format_utc_precise,
    serialize_activity_instance,
    serialize_metric_definition,
    serialize_split_definition,
)
from services.session_runtime import get_session_template_color, get_session_template_name
from services.service_types import JsonDict, ServiceResult

# Timeline entries come from the entities themselves; these are the event-log
# names that record who made them, where the two differ.
SUPPORT_LOGGED_EVENT_TYPES = {'activity.completed': 'activity_instance.completed'}


GOAL_TIMELINE_TYPES = {
    'activity',
    'child_goal',
    'goal_lifecycle',
}

LEGACY_CHILD_GOAL_TIMELINE_TYPE = 'child_goal'
GOAL_LIFECYCLE_TIMELINE_TYPE = 'goal_lifecycle'


class GoalTimelineService:
    def __init__(self, db_session):
        self.db_session = db_session

    def _validate_owned_root(self, root_id, current_user_id) -> tuple[Goal | None, tuple[str, int] | None]:
        root = validate_root_goal(self.db_session, root_id, owner_id=current_user_id)
        if not root:
            return None, ("Fractal not found or access denied", 404)
        return root, None

    def _collect_goal_subtree(self, goal: Goal) -> list[Goal]:
        result = []
        stack = [goal]
        while stack:
            current = stack.pop()
            if not current or current.deleted_at:
                continue
            result.append(current)
            stack.extend(child for child in (current.children or []) if not child.deleted_at)
        return result

    def _get_effective_levels_by_name(self, current_user_id, root_id):
        system_levels = self.db_session.query(GoalLevel).filter(
            GoalLevel.owner_id == None,
            GoalLevel.deleted_at == None,
        ).all()
        user_global_levels = self.db_session.query(GoalLevel).filter(
            GoalLevel.owner_id == current_user_id,
            GoalLevel.root_id == None,
            GoalLevel.deleted_at == None,
        ).all()
        root_levels = self.db_session.query(GoalLevel).filter(
            GoalLevel.owner_id == current_user_id,
            GoalLevel.root_id == root_id,
            GoalLevel.deleted_at == None,
        ).all()

        levels_by_name = {}
        for level in system_levels:
            levels_by_name[level.name] = level
        for level in user_global_levels:
            levels_by_name[level.name] = level
        for level in root_levels:
            levels_by_name[level.name] = level
        return levels_by_name

    def get_goal_timeline(self, root_id, goal_id, current_user_id, *, limit=50, **kwargs):
        """Bounded display timeline; lifetime summaries use the same projection privately."""
        return self._project_timeline(
            root_id, goal_id, current_user_id,
            limit=max(1, min(int(limit or 50), 200)), **kwargs,
        )

    def _mark_support_changes(self, root_id, entries):
        """Flag entries an admin support session made; owners learn only that it was support."""
        entity_ids = {entry['entity_id'] for entry in entries if entry.get('entity_id')}
        if not entity_ids:
            return
        rows = self.db_session.query(EventLog.id, EventLog.entity_id, EventLog.event_type).filter(
            EventLog.root_id == root_id,
            EventLog.support_session_id.isnot(None),
            EventLog.entity_id.in_(entity_ids),
        ).all()
        if not rows:
            return
        logged = {(row.entity_id, row.event_type) for row in rows}
        log_ids = {row.id for row in rows}
        for entry in entries:
            logged_type = SUPPORT_LOGGED_EVENT_TYPES.get(entry['event_type'], entry['event_type'])
            if (entry.get('entity_id'), logged_type) in logged or entry['id'].split(':', 1)[-1] in log_ids:
                entry['changed_by_support'] = True

    def get_goal_activity_heatmap(
        self, root_id, goal_id, current_user_id, *,
        include_children=True, timezone_name='UTC', day=None,
        page_size=None, cursor=None, metric='events',
    ) -> ServiceResult[JsonDict]:
        root, error = self._validate_owned_root(root_id, current_user_id)
        if error:
            return None, *error
        zone, selected_day, error = parse_heatmap_options(timezone_name, day)
        if error:
            return None, error, 400
        goals = load_fractal_goals_for_serialization(self.db_session, root_id)
        goal = goals.get(goal_id)
        if not goal or goal.deleted_at:
            return None, "Goal not found", 404
        now = datetime.now(timezone.utc)
        start = utc_datetime(goal.created_at)
        end = min(utc_datetime(goal.completed_at), now) if goal.completed and goal.completed_at else now
        # Imported goals with future creation dates still have a valid one-day calendar.
        end = max(start, end)
        if selected_day and not start.astimezone(zone).date() <= selected_day <= end.astimezone(zone).date():
            return None, "Date outside goal lifetime", 400

        def in_range(timestamp):
            occurred = utc_datetime(timestamp)
            return start <= occurred <= end and (
                selected_day is None or occurred.astimezone(zone).date() == selected_day
            )

        activity_range = (start, end)
        day_end = None
        if selected_day is not None:
            day_start, day_end = local_day_bounds(selected_day, zone)
            activity_range = (max(start, day_start), min(end, day_end))
        from services.goal_evidence_read_model import GoalEvidenceReadModel
        scope_ids = {item.id for item in self._collect_goal_subtree(goal)} if include_children else {goal.id}
        evidence = GoalEvidenceReadModel(
            self.db_session, root_id, scope_ids,
            inherited_parent_id=goal.parent_id if goal.inherit_parent_activities and goal.parent_id in goals else None,
            target_goal_id=goal.id,
        )
        if page_size is not None:
            try:
                page, pagination = evidence.page(
                    *activity_range, metric, page_size, cursor,
                    exclusive_end=day_end if selected_day else None,
                )
            except (ValueError, TypeError):
                return None, "Provide a valid timeline mode, cursor and page size (1–100)", 400
            if not page:
                return {'entries': [], 'pagination': pagination}, None, 200
            selected_ids = {entry.id for entry in page}
            instance_ids = {entry.entity_id for entry in page if entry.event_type == 'activity.completed'}
            rich, error, status = self._project_timeline(
                root_id, goal_id, current_user_id, types=['activity', 'goal_lifecycle'],
                include_children=include_children, validated_root=root, preloaded_goals_by_id=goals,
                entry_filter=in_range, activity_range=activity_range,
                selected_entry_ids=selected_ids, activity_instance_ids=instance_ids,
            )
            if error:
                return None, error, status
            if rich is None:
                return None, "Goal history unavailable", 500
            by_id = {entry['id']: entry for entry in rich['entries']}
            return {'entries': [by_id[entry.id] for entry in page if entry.id in by_id],
                    'pagination': pagination}, None, 200
        if selected_day:
            payload, error, status = self._project_timeline(
                root_id, goal_id, current_user_id,
                types=['activity', 'goal_lifecycle'], include_children=include_children,
                validated_root=root, preloaded_goals_by_id=goals, entry_filter=in_range,
                activity_range=activity_range,
            )
            if error:
                return None, error, status
            if payload is None:
                return None, 'Goal history unavailable', 500
            return {'date': selected_day.isoformat(), 'entries': payload['entries']}, None, 200
        return aggregate_goal_days(evidence.days(start, end, zone), start, end, zone, goal.pause_intervals), None, 200

    def _project_timeline(
        self,
        root_id,
        goal_id,
        current_user_id,
        *,
        types=None,
        include_children=True,
        limit=None,
        summary_only=False,
        entry_filter=None,
        activity_range=None,
        selected_entry_ids=None,
        activity_instance_ids=None,
        validated_root=None,
        preloaded_goals_by_id=None,
        preloaded_levels_by_name=None,
        history=None,
    ) -> ServiceResult[JsonDict]:
        if validated_root is not None and (
            validated_root.id != root_id or validated_root.owner_id != current_user_id
        ):
            return None, "Fractal not found or access denied", 404
        if validated_root is None:
            _, error = self._validate_owned_root(root_id, current_user_id)
            if error:
                return None, *error

        history = history or GoalHistoryReadModel(self.db_session, root_id)
        if history.root_id != root_id:
            return None, "History scope does not match fractal", 400
        goals_by_id = preloaded_goals_by_id
        if goals_by_id is None:
            goals_by_id = load_fractal_goals_for_serialization(self.db_session, root_id)
        goal = goals_by_id.get(goal_id)
        if not goal:
            return None, "Goal not found", 404
        effective_levels_by_name = preloaded_levels_by_name or {}
        if preloaded_levels_by_name is None and not summary_only:
            effective_levels_by_name = self._get_effective_levels_by_name(
                current_user_id, root_id,
            )

        if types is None:
            requested_types = set(GOAL_TIMELINE_TYPES)
        else:
            requested_types = set(types) & GOAL_TIMELINE_TYPES

        all_subtree_goals = self._collect_goal_subtree(goal)
        timeline_goals = all_subtree_goals if include_children else [goal]
        timeline_goal_ids = {item.id for item in timeline_goals}
        all_subtree_ids = {item.id for item in all_subtree_goals}
        entries = []

        def source_relationship(source_goal_id):
            if source_goal_id == goal.id:
                return 'self'
            if source_goal_id in all_subtree_ids:
                return 'descendant'
            return 'parent_inherited'

        def append_entry(entry_id, entry_type, timestamp, title, *, category,
                         subtitle=None,
                         entity_id=None, entity_type=None, source_goal=None,
                         relationship=None, payload=None):
            if not timestamp or category not in requested_types:
                return
            if selected_entry_ids is not None and entry_id not in selected_entry_ids:
                return
            if entry_filter and not entry_filter(timestamp):
                return
            entries.append({
                'id': entry_id,
                'type': category,
                'category': category,
                'event_type': entry_type,
                'timestamp': format_utc_precise(timestamp),
                'title': title,
                'subtitle': subtitle,
                'entity_id': entity_id,
                'entity_type': entity_type,
                'source_goal_id': source_goal.id if source_goal else None,
                'source_goal_name': source_goal.name if source_goal else None,
                'relationship': relationship or (source_relationship(source_goal.id) if source_goal else 'self'),
                'payload': payload or {},
            })

        def serialize_timeline_goal(goal_item):
            if summary_only:
                return {'goal_id': goal_item.id}
            level = getattr(goal_item, 'level', None)
            level_name = getattr(level, 'name', None)
            effective_level = effective_levels_by_name.get(level_name) if level_name else None
            display_level = effective_level or level
            level_payload = {
                'id': getattr(display_level, 'id', None),
                'name': getattr(display_level, 'name', level_name),
                'color': getattr(display_level, 'color', None),
                'secondary_color': getattr(display_level, 'secondary_color', None),
                'icon': getattr(display_level, 'icon', None),
            } if display_level else None
            return {
                'goal_id': goal_item.id,
                'goal_name': goal_item.name,
                'type': get_canonical_goal_type(goal_item),
                'level_id': goal_item.level_id,
                'level_name': level_name,
                'icon': getattr(goal_item, 'icon', None),
                'is_smart': all(calculate_smart_status(goal_item).values()),
                'level': level_payload,
                'level_characteristics': level_payload,
                'level_style_source': 'effective' if effective_level else 'goal',
            }

        def serialize_timeline_activity_definition(activity):
            if not activity:
                return None
            return {
                'id': activity.id,
                'name': activity.name,
                'has_sets': activity.has_sets,
                'has_metrics': activity.has_metrics,
                'has_splits': activity.has_splits,
                'metric_definitions': [
                    serialize_metric_definition(metric)
                    for metric in (activity.metric_definitions or [])
                    if not metric.deleted_at
                ],
                'split_definitions': [
                    serialize_split_definition(split)
                    for split in (activity.split_definitions or [])
                    if not split.deleted_at
                ],
            }

        effective_goal_ids = set(timeline_goal_ids)
        parent_goal = None
        if goal.inherit_parent_activities and goal.parent_id:
            parent_goal = goals_by_id.get(goal.parent_id)
            if parent_goal:
                effective_goal_ids.add(parent_goal.id)

        activity_contexts = {}
        direct_activity_rows = history.direct_activities(effective_goal_ids)
        for activity_id, source_goal_id, associated_at in direct_activity_rows:
            source_goal = goals_by_id.get(source_goal_id) or parent_goal
            if source_goal:
                activity_contexts.setdefault(activity_id, []).append((source_goal, associated_at))

        group_rows = history.group_associations(effective_goal_ids)
        group_ids = {row.activity_group_id for row in group_rows}
        activities_by_group = {}
        if group_ids:
            # Keyed by each linked group that reaches the activity: its own group or an ancestor.
            group_activities = history.group_activities(group_ids)
            for activity in group_activities:
                for linked_group_id in history.group_lineage(activity.group_id) & group_ids:
                    activities_by_group.setdefault(linked_group_id, []).append(activity)
        for group_id, source_goal_id, associated_at in group_rows:
            source_goal = goals_by_id.get(source_goal_id) or parent_goal
            if not source_goal:
                continue
            for activity in activities_by_group.get(group_id, []):
                activity_contexts.setdefault(activity.id, []).append((source_goal, associated_at))

        instance_links = history.instance_links(timeline_goal_ids, instance_ids=activity_instance_ids)
        if 'activity' in requested_types and (activity_contexts or instance_links):
            instances = history.instances(list(activity_contexts.keys()), summary_only=summary_only, occurred_range=activity_range, instance_ids=activity_instance_ids, linked_instance_ids=set(instance_links))
            for instance in instances:
                source_goal = next(
                    (
                        candidate_goal
                        for candidate_goal in (
                            goals_by_id[goal_id] for goal_id in sorted(instance_source_goal_ids(
                                instance.id,
                                [item.id for item, _ in activity_contexts.get(instance.activity_definition_id, [])],
                                instance_links, timeline_goal_ids,
                            )) if goal_id in goals_by_id
                        )
                        if instance_contributes_to_goal(instance, candidate_goal)
                        and (candidate_goal.id in timeline_goal_ids or instance_contributes_to_goal(instance, goal))
                    ),
                    None,
                )
                if not source_goal:
                    continue
                event_at = instance.time_stop or instance.time_start or instance.created_at
                if entry_filter and not entry_filter(event_at):
                    continue
                serialized = ({
                    'name': instance.definition.name if instance.definition else 'activity',
                    'duration_seconds': instance.duration_seconds,
                } if summary_only else serialize_activity_instance(instance))
                session = None if summary_only else instance.session
                session_template_name = None
                session_template_color = None
                if session:
                    session_template_name = get_session_template_name(session)
                    session_template_color = get_session_template_color(session)
                append_entry(
                    f"activity_completed:{instance.id}",
                    'activity.completed',
                    instance.time_stop or instance.time_start or instance.created_at,
                    f"Completed {serialized.get('name') or 'activity'}",
                    category='activity',
                    subtitle=session.name if session else None,
                    entity_id=instance.id,
                    entity_type='activity_instance',
                    source_goal=source_goal,
                    payload={
                        **serialized,
                        'activity_definition': None if summary_only else serialize_timeline_activity_definition(instance.definition),
                        'session_name': session.name if session else None,
                        'session_template_name': session_template_name or (session.name if session else None),
                        'session_template_color': session_template_color,
                        'session_date': format_utc((session.session_start or session.created_at) if session else None),
                    },
                )

        if 'activity' in requested_types:
            association_events = history.association_events(effective_goal_ids, limit, event_ids={item.split(':', 1)[1] for item in selected_entry_ids if item.startswith('association_event:')} if selected_entry_ids is not None else None)
            for association_event in association_events:
                event_payload = association_event.payload or {}
                source_goal_id = event_payload.get('goal_id')
                source_goal = goals_by_id.get(source_goal_id) or parent_goal
                if not source_goal:
                    continue
                is_group = association_event.event_type.startswith('activity_group.')
                is_associated = association_event.event_type.endswith('.associated')
                name_key = 'activity_group_name' if is_group else 'activity_name'
                association_name = event_payload.get(name_key) or 'Unknown'
                action_label = 'Associated' if is_associated else 'Disassociated'
                entity_label = 'activity group' if is_group else 'activity instance' if association_event.event_type.startswith('activity_instance.') else 'activity'
                append_entry(
                    f"association_event:{association_event.id}",
                    association_event.event_type,
                    association_event.timestamp,
                    f"{action_label} {entity_label}: {association_name}",
                    category='activity',
                    entity_id=association_event.entity_id,
                    entity_type=association_event.entity_type,
                    source_goal=source_goal,
                    payload=event_payload,
                )

        def append_goal_lifecycle_entries(goal_item, *, category, relationship):
            append_entry(
                f"{category}_created:{goal_item.id}",
                'goal.created',
                goal_item.created_at,
                f"Created goal: {goal_item.name}",
                category=category,
                entity_id=goal_item.id,
                entity_type='goal',
                source_goal=goal_item,
                relationship=relationship,
                payload=serialize_timeline_goal(goal_item),
            )
            if goal_item.completed and goal_item.completed_at:
                append_entry(
                    f"{category}_completed:{goal_item.id}",
                    'goal.completed',
                    goal_item.completed_at,
                    f"Completed goal: {goal_item.name}",
                    category=category,
                    entity_id=goal_item.id,
                    entity_type='goal',
                    source_goal=goal_item,
                    relationship=relationship,
                    payload=serialize_timeline_goal(goal_item),
                )
            elif goal_item.manually_uncompleted_at:
                append_entry(
                    f"{category}_uncompleted:{goal_item.id}",
                    'goal.uncompleted',
                    goal_item.manually_uncompleted_at,
                    f"Uncompleted goal: {goal_item.name}",
                    category=category,
                    entity_id=goal_item.id,
                    entity_type='goal',
                    source_goal=goal_item,
                    relationship=relationship,
                    payload=serialize_timeline_goal(goal_item),
                )

        if GOAL_LIFECYCLE_TIMELINE_TYPE in requested_types:
            lifecycle_goals = timeline_goals
            for lifecycle_goal in lifecycle_goals:
                relationship = 'self' if lifecycle_goal.id == goal.id else 'descendant'
                append_goal_lifecycle_entries(
                    lifecycle_goal,
                    category=GOAL_LIFECYCLE_TIMELINE_TYPE,
                    relationship=relationship,
                )

            pause_goal_ids = {item.id for item in lifecycle_goals}
            if pause_goal_ids:
                pause_intervals = history.pause_intervals(pause_goal_ids)
                for interval in pause_intervals:
                    source_goal = goals_by_id.get(interval.goal_id)
                    if not source_goal:
                        continue
                    relationship = 'self' if source_goal.id == goal.id else 'descendant'
                    payload = {
                        **serialize_timeline_goal(source_goal),
                        'pause_interval_id': interval.id,
                        'paused_at': format_utc(interval.paused_at),
                        'resumed_at': format_utc(interval.resumed_at),
                    }
                    append_entry(
                        f"{GOAL_LIFECYCLE_TIMELINE_TYPE}_paused:{interval.id}",
                        'goal.paused',
                        interval.paused_at,
                        f"Paused goal: {source_goal.name}",
                        category=GOAL_LIFECYCLE_TIMELINE_TYPE,
                        entity_id=source_goal.id,
                        entity_type='goal',
                        source_goal=source_goal,
                        relationship=relationship,
                        payload=payload,
                    )
                    append_entry(
                        f"{GOAL_LIFECYCLE_TIMELINE_TYPE}_resumed:{interval.id}",
                        'goal.resumed',
                        interval.resumed_at,
                        f"Resumed goal: {source_goal.name}",
                        category=GOAL_LIFECYCLE_TIMELINE_TYPE,
                        entity_id=source_goal.id,
                        entity_type='goal',
                        source_goal=source_goal,
                        relationship=relationship,
                        payload=payload,
                    )

        if LEGACY_CHILD_GOAL_TIMELINE_TYPE in requested_types and include_children:
            for child in all_subtree_goals:
                if child.id == goal.id:
                    continue
                append_goal_lifecycle_entries(
                    child,
                    category=LEGACY_CHILD_GOAL_TIMELINE_TYPE,
                    relationship='descendant',
                )

        if not summary_only:
            entries.sort(key=lambda item: item['timestamp'] or '', reverse=True)
        sliced = entries[:limit] if limit is not None else entries
        if not summary_only:
            self._mark_support_changes(root_id, sliced)
        return {
            'entries': sliced,
            'available_types': sorted(GOAL_TIMELINE_TYPES),
            'filters': sorted(requested_types),
            'pagination': {
                'limit': limit,
                'count': len(sliced),
                'total': len(entries),
                'has_more': limit is not None and len(entries) > limit,
            },
        }, None, 200
