import json
import uuid

import models

from blueprints.api_utils import require_owned_root
from models import Program, ProgramDay, Session, SessionTemplate, program_day_templates
from sqlalchemy import distinct
from sqlalchemy.orm import selectinload, with_loader_criteria
from services.events import Event, Events, event_bus
from services.owned_entity_queries import get_owned_session_template
from services.prescriptions import check_section_prescriptions
from services.quota_service import QuotaService
from services.session_runtime import is_quick_session
from services.plan_sections import typed_template_sections
from services.session_plan_capture import SessionPlanCapture, plan_capture_load_options
from services.session_structure import build_template_data_from_session, replace_template_sections
from services.session_template_stats_service import SessionTemplateStatsService
from services.service_types import JsonList, ServiceResult
from validators import validate_session_template_data
from services.client_ids import new_id


STARTER_TEMPLATE_NAME = "Simple Empty Template"
STARTER_TEMPLATE_DESCRIPTION = "A blank one-section session. Start here, add activities as you go."
STARTER_TEMPLATE_DATA = {
    "sections": [{"name": "Main", "activities": []}],
}


def seed_default_template(db_session, root_id, current_user_id):
    """Stage the default template when quota permits; caller owns the transaction."""
    _, quota_error, _ = QuotaService(db_session).check_available(
        current_user_id,
        "session_templates",
    )
    if quota_error:
        return None

    template_data = validate_session_template_data(STARTER_TEMPLATE_DATA)
    _, storage_error, _ = QuotaService(db_session).check_storage_available(
        current_user_id,
        QuotaService._payload_size(
            STARTER_TEMPLATE_NAME,
            STARTER_TEMPLATE_DESCRIPTION,
            template_data,
        ),
    )
    if storage_error:
        return None

    template = SessionTemplate(
        id=str(uuid.uuid4()),
        name=STARTER_TEMPLATE_NAME,
        description=STARTER_TEMPLATE_DESCRIPTION,
        root_id=root_id,
        template_data=json.dumps(template_data),
    )
    db_session.add(template)
    return template


def _load_template_data(raw):
    if isinstance(raw, str):
        try:
            return json.loads(raw)
        except ValueError:
            return None
    return raw


class TemplateService:
    def __init__(self, db_session):
        self.db_session = db_session

    def _validate_owned_root(self, root_id, current_user_id):
        root = require_owned_root(self.db_session, root_id, current_user_id)
        if not root:
            return None, ("Fractal not found or access denied", 404)
        return root, None

    def _active_program_template_ids(self, root_id):
        today = models.utc_now().date()
        rows = (
            self.db_session.query(distinct(program_day_templates.c.session_template_id))
            .join(ProgramDay, ProgramDay.id == program_day_templates.c.program_day_id)
            .join(Program, Program.id == ProgramDay.program_id)
            .filter(
                Program.root_id == root_id,
                Program.start_date <= today,
                Program.end_date >= today,
                program_day_templates.c.session_template_id.isnot(None),
            )
            .all()
        )
        return {row[0] for row in rows if row[0]}

    def _annotate_active_program_usage(self, root_id, templates):
        active_program_template_ids = self._active_program_template_ids(root_id)
        for template in templates:
            template._is_used_in_active_program = template.id in active_program_template_ids

    def list_templates(self, root_id, current_user_id, *, limit=None, offset=0) -> ServiceResult[JsonList]:
        _, error = self._validate_owned_root(root_id, current_user_id)
        if error:
            return None, *error

        templates_q = self.db_session.query(SessionTemplate).filter(
            SessionTemplate.root_id == root_id,
            SessionTemplate.deleted_at.is_(None),
        )
        templates = templates_q.all()
        self._annotate_active_program_usage(root_id, templates)
        stats_service = SessionTemplateStatsService(self.db_session)
        template_ids = [template.id for template in templates]
        stats_by_template = stats_service.persisted_stats_for_templates(root_id, template_ids)
        missing_stats = [template_id for template_id in template_ids if template_id not in stats_by_template]
        for template_id in missing_stats:
            stats_by_template[template_id] = stats_service.recompute_template_stats(root_id, template_id) or {}
        if missing_stats:
            self.db_session.commit()
        for template in templates:
            template._duration_stats = stats_by_template.get(template.id, {})

        templates.sort(
            key=lambda template: (
                template._duration_stats.get("last_used_at") or "",
                template.updated_at or template.created_at,
                template.name.lower(),
            ),
            reverse=True,
        )
        if limit is not None:
            templates = templates[offset:offset + limit]
        return templates, None, 200

    def get_template(self, root_id, template_id, current_user_id) -> ServiceResult[SessionTemplate]:
        _, error = self._validate_owned_root(root_id, current_user_id)
        if error:
            return None, *error

        template = get_owned_session_template(self.db_session, root_id, template_id)
        if not template:
            return None, "Template not found", 404
        self._annotate_active_program_usage(root_id, [template])
        stats_service = SessionTemplateStatsService(self.db_session)
        template._duration_stats = (
            stats_service.persisted_stats_for_templates(root_id, [template.id]).get(template.id)
            or stats_service.recompute_template_stats(root_id, template.id)
            or {}
        )
        self.db_session.commit()
        return template, None, 200

    def create_template(
        self,
        root_id,
        current_user_id,
        data,
        *,
        commit=True,
        pending_events=None,
    ) -> ServiceResult[SessionTemplate]:
        _, error = self._validate_owned_root(root_id, current_user_id)
        if error:
            return None, *error

        quota_service = QuotaService(self.db_session)
        _, quota_error, quota_status = quota_service.check_available(current_user_id, "session_templates")
        if quota_error:
            return None, quota_error, quota_status

        try:
            template_data = validate_session_template_data(data.get('template_data') or {})
            check_section_prescriptions(self.db_session, root_id, template_data.get('sections'))
        except ValueError as exc:
            return None, str(exc), 400
        _, storage_error, storage_status = quota_service.check_storage_available(
            current_user_id,
            QuotaService._payload_size(data.get('name'), data.get('description'), template_data),
        )
        if storage_error:
            return None, storage_error, storage_status

        new_template = SessionTemplate(
            id=new_id(SessionTemplate),
            name=data['name'],
            description=data.get('description', ''),
            root_id=root_id,
            archived_at=models.utc_now() if data.get('is_archived') else None,
            template_data=json.dumps(template_data) if template_data else None,
        )
        self.db_session.add(new_template)
        self.db_session.flush()
        if commit:
            self.db_session.refresh(new_template)
        stats_service = SessionTemplateStatsService(self.db_session)
        new_template._duration_stats = stats_service.recompute_template_stats(root_id, new_template.id) or {}
        event = Event(
            Events.SESSION_TEMPLATE_CREATED,
            {
                'template_id': new_template.id,
                'name': new_template.name,
                'root_id': root_id,
            },
            source='template_service.create_template',
        )
        if commit:
            self.db_session.commit()
            event_bus.emit(event)
        elif pending_events is not None:
            pending_events.append(event)
        return new_template, None, 201

    def _session_for_template(self, root_id, session_id, *, include_plan):
        return self.db_session.query(Session).options(
            selectinload(Session.template),
            selectinload(Session.activity_instances).selectinload(models.ActivityInstance.definition),
            *(plan_capture_load_options() if include_plan else ()),
            with_loader_criteria(models.ActivityInstance, models.ActivityInstance.deleted_at == None, include_aliases=True),
        ).filter(
            Session.id == session_id,
            Session.root_id == root_id,
            Session.deleted_at.is_(None),
        ).first()

    def _capture_plan(self, root_id, session):
        return SessionPlanCapture(self.db_session, root_id, session.activity_instances, session.circuit_runs)

    def create_template_from_session(
        self, root_id, session_id, name, current_user_id, *, include_plan=False,
    ) -> ServiceResult[SessionTemplate]:
        """Save a session's activities as a new template, with what it recorded when the plan is included."""
        _, error = self._validate_owned_root(root_id, current_user_id)
        if error:
            return None, *error

        _, quota_error, quota_status = QuotaService(self.db_session).check_available(current_user_id, "session_templates")
        if quota_error:
            return None, quota_error, quota_status

        session = self._session_for_template(root_id, session_id, include_plan=include_plan)
        if not session:
            return None, "Session not found", 404

        template_data = build_template_data_from_session(
            session,
            typed=include_plan,
            capture=self._capture_plan(root_id, session) if include_plan else None,
        )
        if is_quick_session(session) and not template_data.get('sections'):
            return None, "Quick sessions must include at least one activity", 400

        return self.create_template(root_id, current_user_id, {
            'name': name,
            'description': session.description or '',
            'template_data': template_data,
        })

    def overwrite_template_from_session(
        self, root_id, template_id, current_user_id, *, session_id, include_plan, expected_revision,
    ) -> ServiceResult[SessionTemplate]:
        """Replace a template's sections and activities with a session's; its name, colour and history stay."""
        template, error, status = self.get_template(root_id, template_id, current_user_id)
        if error or template is None:
            return None, error, status
        session = self._session_for_template(root_id, session_id, include_plan=include_plan)
        if not session:
            return None, "Session not found", 404

        session_data = build_template_data_from_session(
            session,
            typed=True,
            capture=self._capture_plan(root_id, session) if include_plan else None,
        )
        if not any(section.get('items') for section in session_data['sections']):
            return None, "Add an activity to the session before updating a template from it", 400
        try:
            template_data = validate_session_template_data(replace_template_sections(
                _load_template_data(template.template_data) or {},
                typed_template_sections(template),
                session_data,
                keep_plans=not include_plan,
            ))
        except ValueError as exc:
            return None, str(exc), 400
        return self._update_loaded_template(root_id, template, {
            'template_data': template_data,
            'expected_revision': expected_revision,
        })

    def update_template(self, root_id, template_id, current_user_id, data) -> ServiceResult[SessionTemplate]:
        template, error, status = self.get_template(root_id, template_id, current_user_id)
        if error or template is None:
            return None, error, status
        return self._update_loaded_template(root_id, template, data)

    def _update_loaded_template(self, root_id, template, data) -> ServiceResult[SessionTemplate]:
        expected = data.pop('expected_revision', None)
        if expected is not None and 'template_data' in data:
            self.db_session.refresh(template, with_for_update=True)
            unchanged = _load_template_data(template.template_data) == data['template_data']
            if (template.revision or 1) != expected and not unchanged:
                self.db_session.rollback()
                return None, {
                    'error': 'This template was changed on another device. Open it again to see the latest version.',
                    'code': 'template_changed',
                }, 409

        if 'name' in data:
            template.name = data['name']
        if 'description' in data:
            template.description = data['description']
        if 'template_data' in data:
            try:
                check_section_prescriptions(self.db_session, root_id, data['template_data'].get('sections'))
            except ValueError as exc:
                return None, str(exc), 400
            if _load_template_data(template.template_data) != data['template_data']:
                # Plans compare against this to offer "Pull template changes".
                template.revision = (template.revision or 1) + 1  # pyright: ignore[reportAttributeAccessIssue] - legacy Column typing
            template.template_data = json.dumps(data['template_data'])
        if 'is_archived' in data:
            template.archived_at = models.utc_now() if data['is_archived'] else None

        self.db_session.commit()
        self.db_session.refresh(template)
        stats_service = SessionTemplateStatsService(self.db_session)
        template._duration_stats = stats_service.recompute_template_stats(root_id, template.id) or {}
        self.db_session.commit()
        event_bus.emit(Event(
            Events.SESSION_TEMPLATE_UPDATED,
            {
                'template_id': template.id,
                'name': template.name,
                'root_id': root_id,
                'updated_fields': list(data.keys()),
            },
            source='template_service.update_template',
        ))
        return template, None, 200

    def delete_template(self, root_id, template_id, current_user_id) -> ServiceResult[dict]:
        template, error, status = self.get_template(root_id, template_id, current_user_id)
        if error:
            return None, error, status

        template_name = template.name
        template.deleted_at = models.utc_now()
        self.db_session.commit()
        event_bus.emit(Event(
            Events.SESSION_TEMPLATE_DELETED,
            {
                'template_id': template.id,
                'name': template_name,
                'root_id': root_id,
            },
            source='template_service.delete_template',
        ))
        return {"message": "Template deleted successfully"}, None, 200
