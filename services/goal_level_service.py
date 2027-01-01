from datetime import datetime, timezone

from models import GoalLevel
from models.goal import REVIEW_CADENCE_UNITS
from services.service_types import JsonList, JsonDict, ServiceResult


class GoalLevelService:
    def __init__(self, db_session):
        self.db_session = db_session

    def list_goal_levels(self, current_user_id, *, root_id=None) -> ServiceResult[JsonList]:
        system_levels = self.db_session.query(GoalLevel).filter_by(owner_id=None, deleted_at=None).all()
        user_global_levels = self.db_session.query(GoalLevel).filter(
            GoalLevel.owner_id == current_user_id,
            GoalLevel.root_id == None,
            GoalLevel.deleted_at == None,
        ).all()

        root_levels = []
        if root_id:
            root_levels = self.db_session.query(GoalLevel).filter(
                GoalLevel.owner_id == current_user_id,
                GoalLevel.root_id == root_id,
                GoalLevel.deleted_at == None,
            ).all()

        level_map = {}
        for level in system_levels:
            level_map[level.name] = level
        for level in user_global_levels:
            level_map[level.name] = level
        for level in root_levels:
            level_map[level.name] = level

        if root_id:
            from models.goal import Goal
            root_goal = self.db_session.query(Goal).filter_by(
                id=root_id,
                owner_id=current_user_id,
                parent_id=None,
                deleted_at=None,
            ).first()
            if root_goal:
                root_level = getattr(root_goal, 'level', None)
                if not root_level and root_goal.level_id:
                    root_level = self.db_session.query(GoalLevel).filter_by(id=root_goal.level_id, deleted_at=None).first()
                if root_level and root_level.name in level_map:
                    setattr(level_map[root_level.name], '_root_goal_name', root_goal.name)
                    if root_goal.icon:
                        setattr(level_map[root_level.name], '_effective_icon', root_goal.icon)

        merged_levels = list(level_map.values())
        merged_levels.sort(key=lambda level: level.rank)
        return merged_levels, None, 200

    def update_goal_level(self, level_id, current_user_id, data) -> ServiceResult[GoalLevel]:
        level = self.db_session.query(GoalLevel).filter_by(id=level_id, deleted_at=None).first()
        if not level:
            return None, "Goal level not found", 404
        if level.owner_id and level.owner_id != current_user_id:
            return None, "Permission denied", 403

        req_root_id = data.get('root_id')
        needs_clone = False
        if level.owner_id is None:
            needs_clone = True
        elif level.owner_id == current_user_id and req_root_id and level.root_id != req_root_id:
            needs_clone = True

        if needs_clone:
            existing_user_clone_q = self.db_session.query(GoalLevel).filter_by(
                owner_id=current_user_id,
                name=level.name,
                deleted_at=None,
            )
            if req_root_id:
                existing_user_clone = existing_user_clone_q.filter_by(root_id=req_root_id).first()
            else:
                existing_user_clone = existing_user_clone_q.filter(GoalLevel.root_id == None).first()

            if existing_user_clone:
                level = existing_user_clone
            else:
                level = GoalLevel(
                    name=level.name,
                    rank=level.rank,
                    color=level.color,
                    secondary_color=getattr(level, 'secondary_color', None),
                    icon=level.icon,
                    owner_id=current_user_id,
                    root_id=req_root_id,
                    track_activities=level.track_activities,
                    requires_smart=getattr(level, 'requires_smart', False),
                    deadline_min_value=level.deadline_min_value,
                    deadline_min_unit=level.deadline_min_unit,
                    deadline_max_value=level.deadline_max_value,
                    deadline_max_unit=level.deadline_max_unit,
                    max_children=level.max_children,
                    description_required=level.description_required,
                    default_deadline_offset_value=level.default_deadline_offset_value,
                    default_deadline_offset_unit=level.default_deadline_offset_unit,
                    sort_children_by=level.sort_children_by,
                    uses_reviews=getattr(level, 'uses_reviews', False),
                    review_cadence_value=getattr(level, 'review_cadence_value', None),
                    review_cadence_unit=getattr(level, 'review_cadence_unit', None),
                )
                self.db_session.add(level)
                self.db_session.flush()

        if 'review_cadence_value' in data or 'review_cadence_unit' in data:
            value, unit = data.get('review_cadence_value'), data.get('review_cadence_unit')
            if (value is None) != (unit is None):
                return None, "Send review_cadence_value and review_cadence_unit together", 400
            if unit is not None and unit not in REVIEW_CADENCE_UNITS:
                return None, f"review_cadence_unit must be one of: {', '.join(REVIEW_CADENCE_UNITS)}", 400
            if value is not None and (not isinstance(value, int) or isinstance(value, bool) or value < 1):
                return None, "review_cadence_value must be a positive whole number", 400

        scalar_fields = (
            'color',
            'secondary_color',
            'icon',
            'deadline_min_unit',
            'deadline_max_unit',
            'default_deadline_offset_unit',
            'sort_children_by',
            'review_cadence_unit',
        )
        bool_fields = (
            'track_activities',
            'requires_smart',
            'description_required',
            'uses_reviews',
        )
        int_fields = (
            'deadline_min_value',
            'deadline_max_value',
            'max_children',
            'default_deadline_offset_value',
            'review_cadence_value',
        )

        for field in scalar_fields:
            if field in data:
                setattr(level, field, data[field])
        for field in bool_fields:
            if field in data:
                setattr(level, field, bool(data[field]))
        for field in int_fields:
            if field in data:
                setattr(level, field, int(data[field]) if data[field] is not None else None)

        if 'icon' in data and level.root_id is not None:
            self._sync_root_goal_icon_from_level(level, current_user_id, data['icon'])

        self.db_session.commit()
        self.db_session.refresh(level)
        return level, None, 200

    def sync_root_level_icon(self, root_goal, icon):
        """Keep the fractal-scoped root GoalLevel's icon in sync with the root goal's icon."""
        if not root_goal or root_goal.parent_id is not None or not root_goal.owner_id or not icon:
            return
        source = getattr(root_goal, 'level', None)
        if not source and root_goal.level_id:
            source = self.db_session.query(GoalLevel).filter_by(id=root_goal.level_id, deleted_at=None).first()
        if not source:
            return
        scoped = self.db_session.query(GoalLevel).filter_by(
            owner_id=root_goal.owner_id,
            root_id=root_goal.id,
            name=source.name,
            deleted_at=None,
        ).first()
        if not scoped:
            base = self.db_session.query(GoalLevel).filter(
                GoalLevel.owner_id == root_goal.owner_id,
                GoalLevel.root_id.is_(None),
                GoalLevel.name == source.name,
                GoalLevel.deleted_at.is_(None),
            ).first() or source
            scoped = GoalLevel(
                name=base.name,
                rank=base.rank,
                color=base.color,
                secondary_color=getattr(base, 'secondary_color', None),
                icon=icon,
                owner_id=root_goal.owner_id,
                root_id=root_goal.id,
                track_activities=base.track_activities,
                requires_smart=getattr(base, 'requires_smart', False),
                deadline_min_value=base.deadline_min_value,
                deadline_min_unit=base.deadline_min_unit,
                deadline_max_value=base.deadline_max_value,
                deadline_max_unit=base.deadline_max_unit,
                max_children=base.max_children,
                description_required=base.description_required,
                default_deadline_offset_value=base.default_deadline_offset_value,
                default_deadline_offset_unit=base.default_deadline_offset_unit,
                sort_children_by=base.sort_children_by,
                uses_reviews=getattr(base, 'uses_reviews', False),
                review_cadence_value=getattr(base, 'review_cadence_value', None),
                review_cadence_unit=getattr(base, 'review_cadence_unit', None),
            )
            self.db_session.add(scoped)
        else:
            scoped.icon = icon

    def _sync_root_goal_icon_from_level(self, level, current_user_id, icon):
        from models.goal import Goal
        root_goal = self.db_session.query(Goal).filter_by(
            id=level.root_id,
            owner_id=current_user_id,
            parent_id=None,
            deleted_at=None,
        ).first()
        if not root_goal:
            return
        root_level = getattr(root_goal, 'level', None)
        if not root_level and root_goal.level_id:
            root_level = self.db_session.query(GoalLevel).filter_by(id=root_goal.level_id, deleted_at=None).first()
        if root_level and root_level.name == level.name:
            root_goal.icon = icon
            root_goal.row_version += 1

    def reset_goal_level(self, level_id, current_user_id) -> ServiceResult[JsonDict]:
        level = self.db_session.query(GoalLevel).filter_by(id=level_id, owner_id=current_user_id).first()
        if not level:
            return None, "Custom goal level not found or permission denied", 404

        system_default = self.db_session.query(GoalLevel).filter_by(
            name=level.name,
            owner_id=None,
            deleted_at=None,
        ).first()
        if system_default:
            from models.goal import Goal, GoalSequenceTrack

            user_goals = self.db_session.query(Goal).filter_by(owner_id=current_user_id, level_id=level.id).all()
            for goal in user_goals:
                goal.level_id = system_default.id
            # Every goal on the level moves together, so its sequences stay one level; keep the track in step.
            track_ids = {goal.sequence_track_id for goal in user_goals if goal.sequence_track_id}
            if track_ids:
                self.db_session.query(GoalSequenceTrack).filter(
                    GoalSequenceTrack.id.in_(track_ids),
                ).update({GoalSequenceTrack.level_id: system_default.id}, synchronize_session=False)

        if level.root_id is not None:
            self._sync_root_goal_icon_from_level(level, current_user_id, None)

        level.deleted_at = datetime.now(timezone.utc)
        self.db_session.commit()
        return {"status": "success", "message": "Goal level reset to system default"}, None, 200
