"""Turn what a session recorded into planned values ("prescriptions") for a template.

``capture_activity`` and ``capture_circuit`` are pure functions over serialized work, with the
rules of the web's Copy (``client/src/utils/loggedSessionPlan.js`` and ``planCopy.js``);
``tests/fixtures/plan_capture_cases.json`` runs the same cases through both. Two rules are this
module's own: a set, a round's activity or a duration with nothing recorded keeps what it was
planned with, so saving halfway through a session loses nothing. Notes are never captured.
"""
from sqlalchemy.orm import joinedload, selectinload

from models import ActivityInstance, ActivitySet, CircuitDefinition, MetricValue, Session
from services._serialize_activities import serialize_activity_set, serialize_circuit_run, serialize_metric_value
from services.circuit_rules import MAX_CIRCUIT_ROUNDS
from services.circuit_service import CircuitService
from services.prescriptions import (
    active_tag_ids,
    circuit_prescription_tag_ids,
    load_activity_definitions,
    metric_value_error,
)
from validators.prescriptions import (
    MAX_PRESCRIPTION_DURATION_SECONDS,
    MAX_PRESCRIPTION_SETS,
    MAX_PRESCRIPTION_TAGS,
    validate_circuit_prescription,
    validate_prescription,
)


def _tags(tag_ids, active_tags):
    return [tag_id for tag_id in dict.fromkeys(tag_ids or []) if tag_id in active_tags][:MAX_PRESCRIPTION_TAGS]


def _catalog_ids(tags, key='id'):
    return [tag[key] for tag in tags or [] if tag.get(key)]


def _entries(entries, columns):
    """Values for the activity's current metric columns only, one per column."""
    kept = {}
    for entry in entries or []:
        column = (entry.get('metric_id'), entry.get('split_id'))
        value = entry.get('value')
        accepts = columns.get(column)
        if value is not None and accepts and accepts(value):
            kept[column] = {'metric_id': column[0], 'split_id': column[1], 'value': value}
    return list(kept.values())


def _at(items, index):
    return items[index] if items and index < len(items) else {}


def _duration(recorded, planned):
    seconds = recorded or (planned or {}).get('duration_seconds')
    return seconds if seconds and 1 <= seconds <= MAX_PRESCRIPTION_DURATION_SECONDS else None


def capture_activity(activity, planned, *, has_sets, columns, active_tags):
    """An activity's prescription, or None when there is nothing to plan.

    ``columns`` maps each (metric id, split id) the activity still records to a check that
    accepts a value; ``active_tags`` holds the tag ids a plan may name.
    """
    planned = planned or {}
    captured = {
        'tags': _tags(_catalog_ids(activity.get('tags')), active_tags),
        'duration_seconds': _duration(activity.get('duration_seconds'), planned),
    }
    if has_sets:
        captured['sets'] = [
            {
                'metrics': _entries(logged.get('metrics'), columns)
                or _entries(_at(planned.get('sets'), index).get('metrics'), columns),
                'tags': _tags(_catalog_ids(logged.get('tags')), active_tags),
            }
            for index, logged in enumerate((activity.get('sets') or [])[:MAX_PRESCRIPTION_SETS])
        ]
    else:
        captured['metrics'] = _entries(activity.get('metrics'), columns) or _entries(planned.get('metrics'), columns)
    return validate_prescription(captured)


def capture_circuit(run, planned, *, columns_by_slot, active_tags):
    """A circuit run's prescription, for the slots its circuit still has."""
    planned = planned or {}
    source_ids = {slot['id']: slot.get('source_slot_id') for slot in run.get('slots') or []}
    rounds = []
    for index, logged in enumerate((run.get('rounds') or [])[:MAX_CIRCUIT_ROUNDS]):
        planned_slots = {slot['slot_id']: slot for slot in _at(planned.get('rounds'), index).get('slots') or []}
        slots = []
        for member in logged.get('members') or []:
            slot_id = source_ids.get(member.get('circuit_run_slot_id'))
            columns = columns_by_slot.get(slot_id)
            if columns is None:
                continue
            slots.append({
                'slot_id': slot_id,
                'metrics': _entries(member.get('metrics'), columns)
                or _entries(planned_slots.get(slot_id, {}).get('metrics'), columns),
                'tags': _tags(_catalog_ids(member.get('tags')), active_tags),
            })
        rounds.append({'slots': slots, 'tags': _tags(_catalog_ids(logged.get('tags'), 'definition_id'), active_tags)})
    return validate_circuit_prescription({
        'tags': _tags(_catalog_ids(run.get('tags'), 'definition_id'), active_tags),
        'duration_seconds': _duration(run.get('duration_seconds'), planned),
        'rounds': rounds,
    })


def _columns(definition):
    """The metric columns an activity records now, as the web's ``getPrescriptionColumns``."""
    splits = [split.id for split in definition.split_definitions if split.deleted_at is None]
    split_ids = splits if definition.has_splits and splits else [None]
    return {
        (metric.id, split_id): lambda value, metric=metric: metric_value_error(metric, value) is None
        for metric in definition.metric_definitions
        if metric.deleted_at is None and metric.is_active is not False
        for split_id in split_ids
    }


def _activity_payload(instance):
    return {
        'tags': [{'id': tag.id} for tag in instance.tags],
        'duration_seconds': instance.duration_seconds,
        'sets': [serialize_activity_set(row) for row in instance.sets],
        'metrics': [serialize_metric_value(value) for value in instance.metric_values if value.activity_set_id is None],
    }


def _run_payload(run):
    """The serialized run, with each member's own tags (its set's, or its instance's)."""
    payload = serialize_circuit_run(run)
    sources = {
        member.id: member.activity_set or member.activity_instance
        for circuit_round in run.rounds
        for member in circuit_round.members
    }
    for circuit_round in payload['rounds']:
        for member in circuit_round['members']:
            source = sources[member['id']]
            member['tags'] = [{'id': tag.id} for tag in (source.tags if source else [])]
    return payload


def _activity_tag_ids(payload):
    return [tag_id for holder in [payload, *payload['sets']] for tag_id in _catalog_ids(holder['tags'])]


def _run_tag_ids(payload):
    return circuit_prescription_tag_ids({
        'tags': _catalog_ids(payload['tags'], 'definition_id'),
        'rounds': [{
            'tags': _catalog_ids(circuit_round['tags'], 'definition_id'),
            'slots': [{'tags': _catalog_ids(member['tags'])} for member in circuit_round['members']],
        } for circuit_round in payload['rounds']],
    })


def plan_capture_load_options():
    """Everything a capture reads from a session, so its size doesn't add queries."""
    values = (joinedload(MetricValue.definition), joinedload(MetricValue.split))
    return (
        selectinload(Session.activity_instances).options(
            selectinload(ActivityInstance.tags),
            selectinload(ActivityInstance.metric_values).options(*values),
            selectinload(ActivityInstance.sets).options(
                selectinload(ActivitySet.tags),
                selectinload(ActivitySet.metric_values).options(*values),
            ),
        ),
        selectinload(Session.circuit_runs).options(*CircuitService.run_options()),
    )


class SessionPlanCapture:
    """Captured prescriptions of one session's activities and circuit runs, by their ids."""

    def __init__(self, db_session, root_id, instances, runs):
        activities = {instance.id: _activity_payload(instance) for instance in instances}
        circuits = {run.id: _run_payload(run) for run in runs}
        active_tags = active_tag_ids(db_session, root_id, {
            *(tag_id for payload in activities.values() for tag_id in _activity_tag_ids(payload)),
            *(tag_id for payload in circuits.values() for tag_id in _run_tag_ids(payload)),
        })
        slots = self._circuit_slots(db_session, root_id, {run.circuit_definition_id for run in runs})
        definitions = load_activity_definitions(db_session, root_id, {
            *(instance.activity_definition_id for instance in instances),
            *(slot.activity_definition_id for circuit_slots in slots.values() for slot in circuit_slots),
        })
        columns = {definition.id: _columns(definition) for definition in definitions.values()}
        self.activities = {
            instance.id: capture_activity(
                activities[instance.id],
                instance.prescription,
                has_sets=definitions[instance.activity_definition_id].has_sets,
                columns=columns[instance.activity_definition_id],
                active_tags=active_tags,
            )
            for instance in instances
            if instance.activity_definition_id in definitions
        }
        self.circuits = {
            run.id: capture_circuit(
                circuits[run.id],
                run.prescription,
                columns_by_slot={
                    slot.id: columns[slot.activity_definition_id]
                    for slot in slots[run.circuit_definition_id]
                    if slot.activity_definition_id in columns
                },
                active_tags=active_tags,
            )
            for run in runs
            if run.circuit_definition_id in slots
        }

    @staticmethod
    def _circuit_slots(db_session, root_id, circuit_ids):
        circuit_ids.discard(None)
        if not circuit_ids:
            return {}
        circuits = db_session.query(CircuitDefinition).options(selectinload(CircuitDefinition.slots)).filter(
            CircuitDefinition.root_id == root_id,
            CircuitDefinition.id.in_(circuit_ids),
            CircuitDefinition.deleted_at.is_(None),
        ).all()
        return {circuit.id: circuit.slots for circuit in circuits}
