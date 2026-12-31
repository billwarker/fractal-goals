import logging
from sqlalchemy.orm import selectinload, with_loader_criteria
from sqlalchemy import select

from models import Goal, Session, ActivityInstance, session_goals
from services.goal_loading import load_fractal_goals_for_serialization
from services.serializers import serialize_goal
from services.goal_type_utils import get_canonical_goal_type
from services.view_serializers import serialize_session_goals_view_payload
from services.goal_contribution import resolve_contribution_goal
from services.instance_goal_evidence import load_instance_goal_ids

logger = logging.getLogger(__name__)

class GoalTreeService:
    def __init__(self, db_session):
        self.db_session = db_session

    @staticmethod
    def _collect_goal_ids_with_ancestors(goal_ids, goals_by_id):
        collected = set()
        for goal_id in goal_ids:
            current = goals_by_id.get(goal_id)
            while current:
                if current.id in collected:
                    break
                collected.add(current.id)
                current = goals_by_id.get(current.parent_id)
        return collected

    @staticmethod
    def _prune_tree_to_goal_ids(serialized_node, allowed_ids):
        if not serialized_node:
            return None

        kept_children = []
        for child in serialized_node.get('children', []) or []:
            pruned_child = GoalTreeService._prune_tree_to_goal_ids(child, allowed_ids)
            if pruned_child:
                kept_children.append(pruned_child)

        if serialized_node.get('id') in allowed_ids or kept_children:
            next_node = dict(serialized_node)
            next_node['children'] = kept_children
            return next_node

        return None

    @staticmethod
    def _session_contribution_timestamp(session_obj):
        return (
            session_obj.session_start
            or session_obj.session_end
            or session_obj.completed_at
            or session_obj.created_at
        )

    @staticmethod
    def _resolve_activity_goal_ids_for_session(goals, goals_by_id, timestamp):
        resolved_ids = []
        seen = set()
        for goal in goals:
            if not goal or goal.deleted_at:
                continue
            contribution_goal = resolve_contribution_goal(goal, timestamp, goals_by_id)
            if not contribution_goal:
                continue
            if contribution_goal.id in seen:
                continue
            seen.add(contribution_goal.id)
            resolved_ids.append(contribution_goal.id)
        return resolved_ids

    def get_session_goals_view_payload(self, current_user, root_id, session_id):
        from services.session_service import SessionService
        from blueprints.api_utils import require_owned_root
        
        root = require_owned_root(self.db_session, root_id, current_user.id)
        if not root:
            return None, {"error": "Fractal not found or access denied"}, 404

        session_obj = self.db_session.query(Session).options(
            selectinload(Session.goals),
            selectinload(Session.activity_instances),
            with_loader_criteria(ActivityInstance, ActivityInstance.deleted_at == None, include_aliases=True),
        ).filter(
            Session.id == session_id,
            Session.root_id == root_id,
            Session.deleted_at == None
        ).first()
        
        if not session_obj:
            return None, {"error": "Session not found in this fractal"}, 404

        goals_by_id = load_fractal_goals_for_serialization(self.db_session, root_id)
        root = goals_by_id.get(root_id, root)
        root_tree = serialize_goal(root)

        session_service = SessionService(self.db_session)
        session_goal_select = select(session_goals.c.goal_id)
        includes_source = session_service._session_goals_supports_source()
        if includes_source:
            session_goal_select = select(session_goals.c.goal_id, session_goals.c.association_source)
        session_goals_rows = self.db_session.execute(
            session_goal_select.where(
                session_goals.c.session_id == session_id,
                session_goals.c.deleted_at.is_(None),
            )
        ).all()
        session_goal_ids = [row.goal_id for row in session_goals_rows]
        session_goal_sources = {
            row.goal_id: (getattr(row, 'association_source', None) if includes_source else None) or 'manual'
            for row in session_goals_rows
        }
        manual_goal_ids = [
            goal_id
            for goal_id in session_goal_ids
            if session_goal_sources.get(goal_id) == 'manual'
        ]

        session_activity_instances = [
            instance
            for instance in (session_obj.activity_instances or [])
            if instance.deleted_at is None
        ]
        session_activity_ids = sorted({
            inst.activity_definition_id
            for inst in session_activity_instances
            if inst.activity_definition_id
        })

        activity_goal_ids_by_activity = {}
        if session_activity_ids:
            effective_goals_by_activity = session_service._get_effective_activity_goals(root_id, session_activity_ids)
            session_contribution_timestamp = self._session_contribution_timestamp(session_obj)
            for activity_id, goals in effective_goals_by_activity.items():
                activity_goal_ids_by_activity[activity_id] = self._resolve_activity_goal_ids_for_session(
                    [
                        goal for goal in goals
                        if goal.root_id == root_id
                    ],
                    goals_by_id,
                    session_contribution_timestamp,
                )

        automatic_goal_ids = {
            goal_id
            for goal_ids in activity_goal_ids_by_activity.values()
            for goal_id in goal_ids
        }
        instance_goal_ids = load_instance_goal_ids(
            self.db_session, root_id, instance_ids={item.id for item in session_activity_instances},
        )
        # A one-off link counts for the linked goal and every goal above it, as evidence does
        # (services/instance_goal_evidence.py), so its branch reads as evidenced to the root.
        automatic_goal_ids.update(self._collect_goal_ids_with_ancestors(
            {goal_id for ids in instance_goal_ids.values() for goal_id in ids if goal_id in goals_by_id},
            goals_by_id,
        ))
        structural_goal_ids = set(manual_goal_ids) | automatic_goal_ids
        visible_goal_ids = self._collect_goal_ids_with_ancestors(
            structural_goal_ids,
            goals_by_id
        )
        visible_goal_ids.add(root_id)
        pruned_goal_tree = self._prune_tree_to_goal_ids(root_tree, visible_goal_ids) or root_tree

        payload = serialize_session_goals_view_payload(
            goal_tree=pruned_goal_tree,
            session_goal_ids=session_goal_ids,
            session_goal_sources=session_goal_sources,
            manual_goal_ids=manual_goal_ids,
            automatic_goal_ids=sorted(automatic_goal_ids),
            session_activity_ids=session_activity_ids,
            activity_goal_ids_by_activity=activity_goal_ids_by_activity,
        )
        
        return payload, None, 200
