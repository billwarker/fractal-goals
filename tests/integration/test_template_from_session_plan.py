"""Saving a session, with its plan, as a new template or over an existing one."""
from datetime import datetime, timedelta, timezone
import uuid

import pytest

import models
from config import config
from models import ActivityInstance, ActivitySet, MetricValue, Session, SessionTemplate
from services.session_plan_capture import SessionPlanCapture
from services.template_service import TemplateService
from tests.conftest import session_headers_for


@pytest.fixture
def planned_template(db_session, sample_ultimate_goal, sample_activity_definition):
    weight = next(metric for metric in sample_activity_definition.metric_definitions if metric.name == "Weight")
    template = SessionTemplate(
        id=str(uuid.uuid4()), name="Push day", description="Keep me", root_id=sample_ultimate_goal.id,
        template_data={"template_color": "#112233", "sections": [{"id": "sec-1", "name": "Main", "items": [{
            "type": "activity", "activity_definition_id": sample_activity_definition.id, "item_key": "bench-key",
            "name": "Bench Press", "prescription": {"schema": 1, "duration_seconds": 1800, "sets": [
                {"metrics": [{"metric_id": weight.id, "split_id": None, "value": 60}], "notes": None},
                {"metrics": [{"metric_id": weight.id, "split_id": None, "value": 70}], "notes": None},
            ]},
        }]}]},
    )
    db_session.add(template)
    db_session.commit()
    template.weight_id = weight.id
    return template


@pytest.fixture
def logged_session(authed_client, db_session, sample_ultimate_goal, planned_template):
    """A session started from the template: first set logged, second untouched, nine minutes recorded."""
    created = authed_client.post(f"/api/{sample_ultimate_goal.id}/sessions", json={
        "name": "Push day", "template_id": planned_template.id,
    })
    assert created.status_code == 201, created.get_json()
    session = db_session.get(Session, created.get_json()["id"])
    instance = session.activity_instances[0]
    assert instance.prescription["duration_seconds"] == 1800
    first = min(instance.sets, key=lambda row: row.sort_order)
    db_session.add(MetricValue(
        activity_instance_id=instance.id, activity_set_id=first.id,
        metric_definition_id=planned_template.weight_id, value=65,
    ))
    instance.duration_seconds = 540
    db_session.commit()
    return session


def _overwrite(client, root, template, session_id, **body):
    return client.post(
        f"/api/{root.id}/session-templates/{template.id}/overwrite-from-session",
        json={"session_id": session_id, "include_plan": True, "expected_revision": 1, **body},
    )


def _values(item):
    return [[entry["value"] for entry in planned["metrics"]] for planned in item["prescription"]["sets"]]


def test_a_new_template_can_hold_the_sessions_plan(authed_client, sample_ultimate_goal, logged_session):
    url = f"/api/{sample_ultimate_goal.id}/sessions/{logged_session.id}/create-template"
    created = authed_client.post(url, json={"name": "Copy", "include_plan": True})
    assert created.status_code == 201, created.get_json()
    item = created.get_json()["template_data"]["sections"][0]["items"][0]
    assert item["item_key"]
    assert item["prescription"]["duration_seconds"] == 540
    assert _values(item) == [[65], [70]]

    bare = authed_client.post(url, json={"name": "Bare"}).get_json()
    assert "prescription" not in bare["template_data"]["sections"][0]["activities"][0]


def test_overwriting_with_the_plan_keeps_the_templates_identity(
    authed_client, sample_ultimate_goal, planned_template, logged_session,
):
    response = _overwrite(authed_client, sample_ultimate_goal, planned_template, logged_session.id)
    assert response.status_code == 200, response.get_json()
    template = response.get_json()
    assert (template["name"], template["description"], template["template_color"]) == ("Push day", "Keep me", "#112233")
    assert template["revision"] == 2
    section = template["template_data"]["sections"][0]
    assert section["id"] == "sec-1"
    assert section["items"][0]["item_key"] == "bench-key"
    assert section["items"][0]["prescription"]["duration_seconds"] == 540
    assert _values(section["items"][0]) == [[65], [70]]


def test_overwriting_without_the_plan_changes_only_the_selection(
    authed_client, db_session, sample_ultimate_goal, planned_template, logged_session,
):
    stretch = models.ActivityDefinition(
        id=str(uuid.uuid4()), root_id=sample_ultimate_goal.id, name="Stretch", has_sets=False, has_metrics=False,
    )
    db_session.add(stretch)
    db_session.flush()
    db_session.add(ActivityInstance(
        id="stretch", session_id=logged_session.id, root_id=sample_ultimate_goal.id,
        activity_definition_id=stretch.id, duration_seconds=60,
    ))
    db_session.commit()

    response = _overwrite(
        authed_client, sample_ultimate_goal, planned_template, logged_session.id, include_plan=False,
    )
    assert response.status_code == 200, response.get_json()
    items = [item for section in response.get_json()["template_data"]["sections"] for item in section["items"]]
    assert _values(items[0]) == [[60], [70]]
    assert items[0]["prescription"]["duration_seconds"] == 1800
    assert items[1]["activity_definition_id"] == stretch.id
    assert "prescription" not in items[1]


def test_a_template_changed_elsewhere_is_not_overwritten(
    authed_client, db_session, sample_ultimate_goal, planned_template, logged_session,
):
    planned_template.revision = 3
    db_session.commit()
    response = _overwrite(authed_client, sample_ultimate_goal, planned_template, logged_session.id)
    assert response.status_code == 409
    assert response.get_json()["code"] == "template_changed"


def test_an_empty_session_cannot_wipe_a_template(
    authed_client, db_session, sample_ultimate_goal, planned_template, test_user,
):
    empty = Session(
        id=str(uuid.uuid4()), root_id=sample_ultimate_goal.id, owner_id=test_user.id, name="Empty",
        session_start=datetime.now(timezone.utc),
        attributes={"session_data": {"sections": [{"name": "Main", "items": []}]}},
    )
    db_session.add(empty)
    db_session.commit()
    response = _overwrite(authed_client, sample_ultimate_goal, planned_template, empty.id)
    assert response.status_code == 400
    assert "Add an activity" in response.get_json()["error"]


def test_deleted_or_foreign_sessions_and_templates_are_not_found(
    authed_client, client, db_session, sample_ultimate_goal, planned_template, logged_session,
):
    accepted = models.utc_now()
    stranger = models.User(
        id=str(uuid.uuid4()), username="stranger", email="stranger@example.com",
        terms_accepted_version=config.TERMS_VERSION, terms_accepted_at=accepted,
        privacy_accepted_version=config.PRIVACY_VERSION, privacy_accepted_at=accepted,
    )
    stranger.set_password("Password123!")
    db_session.add(stranger)
    db_session.commit()
    foreign = client.post(
        f"/api/{sample_ultimate_goal.id}/session-templates/{planned_template.id}/overwrite-from-session",
        json={"session_id": logged_session.id, "expected_revision": 1},
        headers=session_headers_for(stranger),
    )
    assert foreign.status_code == 404

    assert _overwrite(authed_client, sample_ultimate_goal, planned_template, "missing").status_code == 404
    logged_session.deleted_at = models.utc_now()
    db_session.commit()
    assert _overwrite(authed_client, sample_ultimate_goal, planned_template, logged_session.id).status_code == 404
    logged_session.deleted_at = None
    planned_template.deleted_at = models.utc_now()
    db_session.commit()
    assert _overwrite(authed_client, sample_ultimate_goal, planned_template, logged_session.id).status_code == 404


def test_circuits_are_captured_with_their_rounds_and_time(
    authed_client, db_session, sample_ultimate_goal, planned_template, sample_activity_definition,
):
    circuit = authed_client.post(f"/api/{sample_ultimate_goal.id}/circuits", json={
        "name": "Finisher", "slots": [{"activity_definition_id": sample_activity_definition.id}],
    }).get_json()
    slot_id = circuit["slots"][0]["id"]
    planned_template.template_data = {"sections": [{"name": "Main", "items": [{
        "type": "circuit", "circuit_definition_id": circuit["id"], "item_key": "circ",
        "prescription": {"schema": 1, "duration_seconds": 600, "rounds": [
            {"slots": [{"slot_id": slot_id, "metrics": [
                {"metric_id": planned_template.weight_id, "split_id": None, "value": 40},
            ]}], "notes": None},
            {"slots": [], "notes": None},
        ]},
    }]}]}
    db_session.commit()
    session_id = authed_client.post(f"/api/{sample_ultimate_goal.id}/sessions", json={
        "name": "Circuit", "template_id": planned_template.id,
    }).get_json()["id"]
    run = db_session.query(models.CircuitRun).filter_by(session_id=session_id).one()
    assert run.prescription["duration_seconds"] == 600
    second = db_session.get(ActivitySet, run.rounds[1].members[0].activity_set_id)
    db_session.add(MetricValue(
        activity_instance_id=second.activity_instance_id, activity_set_id=second.id,
        metric_definition_id=planned_template.weight_id, value=45,
    ))
    run.status = "completed"
    run.time_start = models.utc_now()
    run.time_stop = run.completed_at = run.time_start + timedelta(seconds=700)
    run.duration_seconds = 700
    db_session.commit()

    response = _overwrite(authed_client, sample_ultimate_goal, planned_template, session_id)
    assert response.status_code == 200, response.get_json()
    item = response.get_json()["template_data"]["sections"][0]["items"][0]
    assert (item["type"], item["item_key"]) == ("circuit", "circ")
    assert item["prescription"]["duration_seconds"] == 700
    assert [
        [entry["value"] for slot in planned["slots"] for entry in slot["metrics"]]
        for planned in item["prescription"]["rounds"]
    ] == [[40], [45]]


def test_a_deleted_circuits_plan_is_not_captured(
    authed_client, db_session, sample_ultimate_goal, planned_template, sample_activity_definition,
):
    circuit = authed_client.post(f"/api/{sample_ultimate_goal.id}/circuits", json={
        "name": "Finisher", "slots": [{"activity_definition_id": sample_activity_definition.id}],
    }).get_json()
    planned_template.template_data = {"sections": [{"name": "Main", "items": [{
        "type": "circuit", "circuit_definition_id": circuit["id"], "item_key": "circ",
        "prescription": {"schema": 1, "rounds": [{"slots": [], "notes": None}]},
    }]}]}
    db_session.commit()
    session_id = authed_client.post(f"/api/{sample_ultimate_goal.id}/sessions", json={
        "name": "Circuit", "template_id": planned_template.id,
    }).get_json()["id"]
    session = db_session.get(Session, session_id)
    assert SessionPlanCapture(db_session, sample_ultimate_goal.id, [], session.circuit_runs).circuits
    db_session.get(models.CircuitDefinition, circuit["id"]).deleted_at = models.utc_now()
    db_session.commit()
    assert SessionPlanCapture(db_session, sample_ultimate_goal.id, [], session.circuit_runs).circuits == {}


def test_a_longer_session_takes_no_more_queries(
    db_session, sample_ultimate_goal, planned_template, logged_session, sample_activity_definition,
    test_user, query_counter,
):
    def capture():
        db_session.commit()
        db_session.expire_all()
        user_id, root_id, session_id = test_user.id, sample_ultimate_goal.id, logged_session.id
        service = TemplateService(db_session)
        assert user_id
        before = query_counter["total"]
        session = service._session_for_template(root_id, session_id, include_plan=True)
        assert service._capture_plan(root_id, session).activities
        return query_counter["total"] - before

    short = capture()
    tag = models.ActivityTagDefinition(
        id=str(uuid.uuid4()), root_id=sample_ultimate_goal.id, name="Heavy",
    )
    db_session.add(tag)
    for index in range(4):
        instance = ActivityInstance(
            id=str(uuid.uuid4()), session_id=logged_session.id, root_id=sample_ultimate_goal.id,
            activity_definition_id=sample_activity_definition.id, tags=[tag],
        )
        db_session.add(instance)
        for order in range(3):
            row = ActivitySet(id=str(uuid.uuid4()), activity_instance_id=instance.id, sort_order=order, tags=[tag])
            db_session.add(row)
            db_session.flush()
            db_session.add(MetricValue(
                activity_instance_id=instance.id, activity_set_id=row.id,
                metric_definition_id=planned_template.weight_id, value=50 + index,
            ))
    # One more for the tags the first session had none of.
    assert capture() <= short + 1


def test_a_dated_plan_keeps_its_duration_and_values_after_overwrite_and_pull(
    authed_client, db_session, sample_ultimate_goal, planned_template, logged_session, test_user,
):
    from services.plan_sections import merge_template_changes, typed_template_sections

    plan_sections = typed_template_sections(planned_template)
    plan_sections[0]["items"][0]["prescription"] = {"schema": 1, "duration_seconds": 2400}
    assert _overwrite(authed_client, sample_ultimate_goal, planned_template, logged_session.id).status_code == 200
    db_session.expire_all()

    merged = merge_template_changes(plan_sections, typed_template_sections(planned_template))
    assert merged[0]["items"][0]["prescription"] == {"schema": 1, "duration_seconds": 2400}
