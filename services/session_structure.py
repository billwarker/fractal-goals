import copy
from typing import Any
import uuid

import models

from services.session_runtime import (
    SESSION_TYPE_NORMAL,
    get_template_color,
)


SECTION_STRUCTURE_KEYS = {'items', 'activities', 'exercises', 'activity_ids'}


def extract_activity_definition_id(raw_item) -> str | None:
    if isinstance(raw_item, str):
        return raw_item
    if not isinstance(raw_item, dict):
        return None

    for key in (
        'activity_id',
        'activity_definition_id',
        'activityId',
        'activityDefinitionId',
        'definition_id',
        'id',
    ):
        value = raw_item.get(key)
        if isinstance(value, str) and value.strip():
            return value

    nested = raw_item.get('activity')
    if isinstance(nested, dict):
        for key in ('id', 'activity_id', 'activity_definition_id'):
            value = nested.get(key)
            if isinstance(value, str) and value.strip():
                return value

    return None


def _active_instances(session):
    return [
        instance
        for instance in (getattr(session, 'activity_instances', None) or [])
        if getattr(instance, 'deleted_at', None) is None
    ]


def _session_runtime_data(session):
    attrs = models._safe_load_json(getattr(session, 'attributes', None), {})
    if not isinstance(attrs, dict):
        return {}
    session_data = attrs.get('session_data')
    if isinstance(session_data, dict):
        return copy.deepcopy(session_data)
    return copy.deepcopy(attrs)


def _template_runtime_data(session):
    return models._safe_load_json(getattr(getattr(session, 'template', None), 'template_data', None), {})


def _resolve_template_color(runtime_data, template_data):
    return get_template_color(template_data) or get_template_color(runtime_data)


def _normalize_duration(value):
    if value in (None, ''):
        return None
    try:
        normalized = int(value)
    except (TypeError, ValueError):
        return None
    return normalized if normalized >= 0 else None


def _copy_section_metadata(section):
    if not isinstance(section, dict):
        return {'name': 'Section'}

    payload = {
        key: copy.deepcopy(value)
        for key, value in section.items()
        if key not in SECTION_STRUCTURE_KEYS
    }
    payload['name'] = payload.get('name') or 'Section'
    return payload


def _build_template_activity_item(instance):
    return {
        'activity_id': instance.activity_definition_id,
        'name': instance.definition.name if getattr(instance, 'definition', None) else 'Activity',
        'type': 'activity',
    }


def _build_circuit_item(run):
    return {
        'type': 'circuit',
        'circuit_definition_id': run.circuit_definition_id,
    }


def _build_duplicate_activity_item(instance):
    return {
        **_build_template_activity_item(instance),
        'instance_id': str(uuid.uuid4()),
        'completed': False,
        'notes': '',
    }


def _ordered_section_instances(runtime_data, active_instances):
    raw_sections = runtime_data.get('sections')
    if not isinstance(raw_sections, list):
        raw_sections = []

    instance_map = {instance.id: instance for instance in active_instances if getattr(instance, 'id', None)}
    ids_by_def = {}
    for instance in active_instances:
        ids_by_def.setdefault(instance.activity_definition_id, []).append(instance.id)

    used_ids = set()
    ordered_sections = []

    for raw_section in raw_sections:
        if not isinstance(raw_section, dict):
            continue

        section = copy.deepcopy(raw_section)
        explicit_ids = section.get('activity_ids') if isinstance(section.get('activity_ids'), list) else []
        normalized_ids = [instance_id for instance_id in explicit_ids if instance_id in instance_map and instance_id not in used_ids]

        raw_items = section.get('items') or section.get('exercises') or section.get('activities') or []

        if not normalized_ids:
            for item in raw_items:
                if not isinstance(item, dict):
                    continue
                if item.get('type') == 'circuit':
                    continue
                instance_id = item.get('activity_instance_id') or item.get('instance_id')
                if instance_id in instance_map and instance_id not in used_ids and instance_id not in normalized_ids:
                    normalized_ids.append(instance_id)

        if not normalized_ids:
            for item in raw_items:
                activity_definition_id = extract_activity_definition_id(item)
                if not activity_definition_id:
                    continue
                for instance_id in ids_by_def.get(activity_definition_id, []):
                    if instance_id in used_ids or instance_id in normalized_ids:
                        continue
                    normalized_ids.append(instance_id)
                    break

        if not normalized_ids and len(raw_sections) == 1:
            normalized_ids = [instance.id for instance in active_instances if instance.id not in used_ids]

        for instance_id in normalized_ids:
            used_ids.add(instance_id)

        ordered_sections.append((
            section,
            [instance_map[instance_id] for instance_id in normalized_ids if instance_id in instance_map],
        ))

    remaining_instances = [instance for instance in active_instances if instance.id not in used_ids]
    if remaining_instances:
        ordered_sections.append((
            {
                'name': 'Main',
                'estimated_duration_minutes': runtime_data.get('total_duration_minutes'),
            },
            remaining_instances,
        ))

    return ordered_sections


def _project_session_sections(
    runtime_data, active_instances, circuit_runs, activity_item_builder, circuit_item_builder=_build_circuit_item,
):
    """Project runtime IDs into reusable activity/circuit definition items.

    Persisted ``items`` reference runtime instance/run IDs. Those IDs must never
    cross a template or duplicate boundary, both of which accept definition IDs.
    """
    raw_sections = runtime_data.get('sections')
    if not isinstance(raw_sections, list):
        raw_sections = []

    instance_by_id = {
        instance.id: instance
        for instance in active_instances
        if getattr(instance, 'id', None)
    }
    run_by_id = {
        run.id: run
        for run in (circuit_runs or [])
        if getattr(run, 'id', None)
    }
    circuit_instance_ids = set()
    for run in (circuit_runs or []):
        circuit_instance_ids.update(
            slot.activity_instance_id
            for slot in (getattr(run, 'slots', None) or [])
            if slot.activity_instance_id
        )
        circuit_instance_ids.update(
            member.activity_instance_id
            for circuit_round in (getattr(run, 'rounds', None) or [])
            for member in (getattr(circuit_round, 'members', None) or [])
            if member.activity_instance_id
        )
    used_instance_ids = set()
    used_run_ids = set()
    sections = []

    for raw_section in raw_sections:
        if not isinstance(raw_section, dict):
            continue
        raw_items = raw_section.get('items')
        if not isinstance(raw_items, list):
            continue

        section = _copy_section_metadata(raw_section)
        items = []
        for raw_item in raw_items:
            if not isinstance(raw_item, dict):
                continue
            if raw_item.get('type') == 'circuit':
                run = run_by_id.get(raw_item.get('circuit_run_id'))
                if run and run.circuit_definition_id:
                    items.append(circuit_item_builder(run))
                    used_run_ids.add(run.id)
                continue

            instance_id = raw_item.get('activity_instance_id') or raw_item.get('instance_id')
            instance = instance_by_id.get(instance_id)
            if not instance or instance.id in circuit_instance_ids:
                continue
            items.append(activity_item_builder(instance))
            used_instance_ids.add(instance.id)

        section['items'] = items
        sections.append(section)

    if not sections:
        for section, instances in _ordered_section_instances(
            runtime_data,
            [instance for instance in active_instances if instance.id not in circuit_instance_ids],
        ):
            payload = _copy_section_metadata(section)
            payload['items'] = [activity_item_builder(instance) for instance in instances]
            sections.append(payload)
            used_instance_ids.update(instance.id for instance in instances)

    remaining_items = [
        activity_item_builder(instance)
        for instance in active_instances
        if instance.id not in used_instance_ids and instance.id not in circuit_instance_ids
    ]
    remaining_items.extend(
        circuit_item_builder(run)
        for run in (circuit_runs or [])
        if run.id not in used_run_ids and run.circuit_definition_id
    )
    if remaining_items:
        sections.append({
            'name': 'Main',
            'estimated_duration_minutes': runtime_data.get('total_duration_minutes'),
            'items': remaining_items,
        })

    return sections


def _typed_item_builders(capture):
    """Builders of typed template items (``validate_section_items``), planned from a capture."""
    def with_plan(item, prescription):
        return {**item, 'prescription': prescription} if prescription else item

    def activity_item(instance):
        return with_plan({
            'type': 'activity',
            'activity_definition_id': instance.activity_definition_id,
            'name': instance.definition.name if instance.definition else 'Activity',
        }, capture and capture.activities.get(instance.id))

    def circuit_item(run):
        return with_plan(
            {**_build_circuit_item(run), 'name': run.name},
            capture and capture.circuits.get(run.id),
        )

    return activity_item, circuit_item


def build_template_data_from_session(session, *, typed=False, capture=None):
    """A template's data from a session's sections.

    ``typed`` writes ``items``, which can hold planned values; ``capture`` (a
    ``SessionPlanCapture``) supplies them. Otherwise sections list bare ``activities``.
    """
    runtime_data = _session_runtime_data(session)
    template_runtime_data = _template_runtime_data(session)
    template_color = _resolve_template_color(runtime_data, template_runtime_data)
    active_instances = _active_instances(session)

    activity_item, circuit_item = (
        _typed_item_builders(capture) if typed else (_build_template_activity_item, _build_circuit_item)
    )

    # Templates have one shape: a quick session's flat activity list becomes one section.
    sections = []
    total_duration_minutes = 0

    for section in _project_session_sections(
        runtime_data,
        active_instances,
        getattr(session, 'circuit_runs', None) or [],
        activity_item,
        circuit_item,
    ):
        normalized_duration = _normalize_duration(
            section.get('duration_minutes', section.get('estimated_duration_minutes'))
        )
        if normalized_duration is not None:
            total_duration_minutes += normalized_duration

        section_payload: dict[str, Any] = _copy_section_metadata(section)
        section_payload.pop('estimated_duration_minutes', None)
        if normalized_duration is not None:
            section_payload['duration_minutes'] = normalized_duration
        section_payload['items' if typed else 'activities'] = copy.deepcopy(section.get('items') or [])
        sections.append(section_payload)

    payload: dict[str, Any] = {'sections': sections}
    fallback_total_duration = _normalize_duration(runtime_data.get('total_duration_minutes'))
    if total_duration_minutes > 0:
        payload['total_duration_minutes'] = total_duration_minutes
    elif fallback_total_duration is not None:
        payload['total_duration_minutes'] = fallback_total_duration

    if template_color:
        payload['template_color'] = template_color

    return payload


def build_duplicate_session_data(session):
    runtime_data = _session_runtime_data(session)
    template_runtime_data = _template_runtime_data(session)
    template_color = _resolve_template_color(runtime_data, template_runtime_data)
    active_instances = _active_instances(session)

    payload = {
        'session_type': SESSION_TYPE_NORMAL,
    }

    template_name = runtime_data.get('template_name') or getattr(getattr(session, 'template', None), 'name', None)
    if template_name:
        payload['template_name'] = template_name

    if template_color:
        payload['template_color'] = template_color

    sections = []
    total_duration_minutes = 0

    for section in _project_session_sections(
        runtime_data,
        active_instances,
        getattr(session, 'circuit_runs', None) or [],
        _build_duplicate_activity_item,
    ):
        normalized_duration = _normalize_duration(
            section.get('estimated_duration_minutes', section.get('duration_minutes'))
        )
        if normalized_duration is not None:
            total_duration_minutes += normalized_duration

        section_payload = _copy_section_metadata(section)
        if normalized_duration is not None:
            section_payload['estimated_duration_minutes'] = normalized_duration
        section_payload['items'] = copy.deepcopy(section.get('items') or [])
        sections.append(section_payload)

    payload['sections'] = sections
    fallback_total_duration = _normalize_duration(runtime_data.get('total_duration_minutes'))
    if total_duration_minutes > 0:
        payload['total_duration_minutes'] = total_duration_minutes
    elif fallback_total_duration is not None:
        payload['total_duration_minutes'] = fallback_total_duration

    return payload


def _match_section(section, existing, used):
    """The unused template section a session section came from: by its template id, else by name."""
    source_id = section.get('template_section_id') or section.get('id')
    candidates = [(index, candidate) for index, candidate in enumerate(existing) if index not in used]
    for matches in (
        lambda candidate: source_id and candidate.get('id') == source_id,
        lambda candidate: candidate.get('name') == section.get('name'),
    ):
        for index, candidate in candidates:
            if matches(candidate):
                used.add(index)
                return candidate
    return None


def _item_definition(item):
    if item.get('type') == 'circuit':
        return 'circuit', item.get('circuit_definition_id')
    return 'activity', extract_activity_definition_id(item)


def replace_template_sections(template_data, existing_sections, session_data, *, keep_plans):
    """A template's data with its sections and items replaced by a session's.

    Everything else about the template stays. A section or item that was already there keeps its
    identity (section id, ``item_key``): program days match their saved plans, and section
    averages their history, by it. ``keep_plans`` also keeps such an item's planned values, for
    when the session's own plan is not wanted.
    """
    used = set()
    sections = []
    for section in session_data.get('sections') or []:
        base = _match_section(section, existing_sections, used) or {}
        free = {}
        for item in base.get('items') or []:
            free.setdefault(_item_definition(item), []).append(item)
        items = []
        for item in section['items']:
            matches = free.get(_item_definition(item))
            previous = matches.pop(0) if matches else {}
            kept = {key: previous[key] for key in ('item_key', 'prescription') if key in previous}
            if not keep_plans:
                kept.pop('prescription', None)
            items.append({**item, **copy.deepcopy(kept)})
        duration = section.get('duration_minutes')
        replacement = {**copy.deepcopy(base), 'name': section['name'], 'items': items} if base else {
            key: value for key, value in section.items() if key not in ('id', 'template_section_id')
        }
        if duration is not None:
            replacement['duration_minutes'] = duration
        sections.append(replacement)

    result = {**copy.deepcopy(template_data), 'sections': sections}
    for key in SECTION_STRUCTURE_KEYS:
        result.pop(key, None)
    total = sum(_normalize_duration(section.get('duration_minutes')) or 0 for section in sections)
    # The old total described the replaced sections.
    result.pop('total_duration_minutes', None)
    if total:
        result['total_duration_minutes'] = total
    return result
