import json
import uuid
from datetime import datetime, timedelta
import pytest

from services.events import Events
from models import ActivityGroup, Note, Program, SessionTemplate, activity_goal_associations, activity_instance_goal_associations, goal_activity_group_associations


@pytest.fixture(params=['direct', 'bulk'], autouse=True)
def goal_note_read_mode(request, monkeypatch):
    if request.param == 'direct':
        return
    from services.note_service import NoteService
    from services.goal_note_read_model import load_root_goal_notes
    original = NoteService.get_goal_notes

    def bulk(self, root_id, goal_id, current_user_id, **kwargs):
        kwargs['preloaded_notes'] = load_root_goal_notes(self.db_session, root_id)
        return original(self, root_id, goal_id, current_user_id, **kwargs)

    monkeypatch.setattr(NoteService, 'get_goal_notes', bulk)


@pytest.mark.integration
class TestNotesApiNanoValidation:
    def test_create_note_rejects_removed_nano_goal_id_field(self, authed_client, sample_goal_hierarchy):
        root = sample_goal_hierarchy['ultimate']

        response = authed_client.post(
            f"/api/{root.id}/notes",
            data=json.dumps({
                "content": "Invalid note link",
                "context_type": "root",
                "context_id": root.id,
                "nano_goal_id": sample_goal_hierarchy['short_term'].id,
            }),
            content_type='application/json'
        )

        assert response.status_code == 400
        data = response.get_json()
        messages = [error.get("message", "") for error in data.get("details", [])]
        assert any("Extra inputs are not permitted" in message for message in messages)

    def test_removed_nano_goal_note_endpoint_returns_not_found(self, authed_client, sample_goal_hierarchy):
        root = sample_goal_hierarchy['ultimate']

        response = authed_client.post(
            f"/api/{root.id}/nano-goal-notes",
            data=json.dumps({
                "name": "Do one strict rep",
                "parent_id": sample_goal_hierarchy['short_term'].id,
            }),
            content_type='application/json'
        )

        assert response.status_code == 404

    def test_note_crud_endpoints_emit_note_events_and_preserve_persistence(
        self,
        authed_client,
        db_session,
        sample_ultimate_goal,
        monkeypatch,
    ):
        root_id = sample_ultimate_goal.id
        emitted = []
        monkeypatch.setattr('services.note_service.event_bus.emit', lambda event: emitted.append(event))

        create_response = authed_client.post(
            f'/api/{root_id}/notes',
            json={
                'content': 'Track this cue',
                'context_type': 'root',
                'context_id': root_id,
            }
        )
        assert create_response.status_code == 201
        created_note = create_response.get_json()
        assert created_note['content'] == 'Track this cue'
        assert [event.name for event in emitted] == [Events.NOTE_CREATED]

        update_response = authed_client.put(
            f'/api/{root_id}/notes/{created_note["id"]}',
            json={'content': 'Track this cue carefully'}
        )
        assert update_response.status_code == 200
        assert update_response.get_json()['content'] == 'Track this cue carefully'
        assert [event.name for event in emitted] == [Events.NOTE_CREATED, Events.NOTE_UPDATED]

        delete_response = authed_client.delete(f'/api/{root_id}/notes/{created_note["id"]}')
        assert delete_response.status_code == 200
        assert [event.name for event in emitted] == [Events.NOTE_CREATED, Events.NOTE_UPDATED, Events.NOTE_DELETED]

        db_session.expire_all()
        deleted_note = db_session.query(Note).filter_by(id=created_note['id']).first()
        assert deleted_note is not None
        assert deleted_note.deleted_at is not None

    def test_create_program_note(self, authed_client, db_session, sample_ultimate_goal):
        root_id = sample_ultimate_goal.id
        program = Program(
            id=str(uuid.uuid4()),
            root_id=root_id,
            name='Program Notes API',
            start_date=datetime.utcnow(),
            end_date=datetime.utcnow() + timedelta(days=14),
            weekly_schedule=[],
        )
        db_session.add(program)
        db_session.commit()

        response = authed_client.post(
            f'/api/{root_id}/notes',
            json={
                'content': 'Keep the main constraint in view',
                'context_type': 'program',
                'context_id': program.id,
            },
        )

        assert response.status_code == 201
        payload = response.get_json()
        assert payload['content'] == 'Keep the main constraint in view'
        assert payload['context_type'] == 'program'
        assert payload['context_id'] == program.id
        assert payload['note_type'] == 'program_note'
        assert payload['program_name'] == 'Program Notes API'

        list_response = authed_client.get(
            f'/api/{root_id}/notes?context_types=program&context_id={program.id}',
        )

        assert list_response.status_code == 200
        notes = list_response.get_json()['notes']
        assert notes[0]['program_name'] == 'Program Notes API'

    def test_goal_notes_endpoint_filters_goal_and_activity_instance_notes(
        self,
        authed_client,
        db_session,
        sample_goal_hierarchy,
        sample_activity_instance,
    ):
        root = sample_goal_hierarchy['ultimate']
        parent = sample_goal_hierarchy['mid_term']
        child = sample_goal_hierarchy['short_term']
        db_session.execute(
            activity_goal_associations.insert().values(
                activity_id=sample_activity_instance.activity_definition_id,
                goal_id=child.id,
            )
        )
        goal_note = Note(
            id=str(uuid.uuid4()),
            root_id=root.id,
            context_type='goal',
            context_id=parent.id,
            goal_id=parent.id,
            content='Parent goal note',
        )
        child_goal_note = Note(
            id=str(uuid.uuid4()),
            root_id=root.id,
            context_type='goal',
            context_id=child.id,
            goal_id=child.id,
            content='Child goal note',
        )
        activity_note = Note(
            id=str(uuid.uuid4()),
            root_id=root.id,
            context_type='activity_instance',
            context_id=sample_activity_instance.id,
            activity_instance_id=sample_activity_instance.id,
            session_id=sample_activity_instance.session_id,
            activity_definition_id=sample_activity_instance.activity_definition_id,
            content='Child activity instance note',
        )
        db_session.add_all([goal_note, child_goal_note, activity_note])
        db_session.commit()

        own_goal_only = authed_client.get(
            f'/api/{root.id}/goals/{parent.id}/notes?include_goal_notes=true&include_activity_instance_notes=false'
        )
        assert own_goal_only.status_code == 200
        assert [note['content'] for note in own_goal_only.get_json()] == ['Parent goal note']

        descendant_activity_only = authed_client.get(
            f'/api/{root.id}/goals/{parent.id}/notes'
            '?include_descendants=true&include_goal_notes=false&include_activity_instance_notes=true'
        )
        assert descendant_activity_only.status_code == 200
        activity_notes = descendant_activity_only.get_json()
        assert [note['content'] for note in activity_notes] == ['Child activity instance note']
        assert activity_notes[0]['note_type'] == 'activity_instance_note'

        no_note_types = authed_client.get(
            f'/api/{root.id}/goals/{parent.id}/notes'
            '?include_descendants=true&include_goal_notes=false&include_activity_instance_notes=false'
        )
        assert no_note_types.status_code == 200
        assert no_note_types.get_json() == []

    def test_goal_notes_include_notes_from_ad_hoc_linked_instances(
        self,
        authed_client,
        db_session,
        sample_goal_hierarchy,
        sample_activity_instance,
    ):
        root = sample_goal_hierarchy['ultimate']
        parent = sample_goal_hierarchy['mid_term']
        child = sample_goal_hierarchy['short_term']
        db_session.add(Note(
            id=str(uuid.uuid4()),
            root_id=root.id,
            context_type='activity_instance',
            context_id=sample_activity_instance.id,
            activity_instance_id=sample_activity_instance.id,
            session_id=sample_activity_instance.session_id,
            activity_definition_id=sample_activity_instance.activity_definition_id,
            content='Linked instance note',
        ))
        db_session.commit()

        def contents(goal, query=''):
            response = authed_client.get(f'/api/{root.id}/goals/{goal.id}/notes{query}')
            assert response.status_code == 200
            return [note['content'] for note in response.get_json()]

        assert contents(child) == []

        db_session.execute(activity_instance_goal_associations.insert().values(
            activity_instance_id=sample_activity_instance.id,
            goal_id=child.id,
            created_at=datetime.utcnow(),
        ))
        db_session.commit()

        assert contents(child) == ['Linked instance note']
        assert contents(parent) == []
        assert contents(parent, '?include_descendants=true') == ['Linked instance note']

        db_session.execute(activity_instance_goal_associations.update().where(
            activity_instance_goal_associations.c.activity_instance_id == sample_activity_instance.id,
        ).values(deleted_at=datetime.utcnow()))
        db_session.commit()
        db_session.expire_all()

        assert contents(child) == []

    @pytest.mark.parametrize('link', ['activity', 'group'])
    def test_goal_notes_leave_out_linked_activity_notes_from_before_the_goal(
        self, authed_client, db_session, sample_goal_hierarchy, sample_activity_instance,
        sample_activity_definition, link,
    ):
        root = sample_goal_hierarchy['ultimate']
        parent = sample_goal_hierarchy['mid_term']
        child = sample_goal_hierarchy['short_term']
        created = datetime(2026, 12, 29, 12)
        parent.created_at = created - timedelta(days=30)
        child.created_at = created

        def add_note(content, created_at):
            db_session.add(Note(
                id=str(uuid.uuid4()), root_id=root.id, context_type='activity_instance',
                context_id=sample_activity_instance.id, activity_instance_id=sample_activity_instance.id,
                session_id=sample_activity_instance.session_id,
                activity_definition_id=sample_activity_definition.id,
                content=content, created_at=created_at,
            ))

        def link_to(goal):
            if link == 'activity':
                db_session.execute(activity_goal_associations.insert().values(
                    activity_id=sample_activity_definition.id, goal_id=goal.id))
            else:
                db_session.execute(goal_activity_group_associations.insert().values(
                    activity_group_id=group.id, goal_id=goal.id))
            db_session.commit()

        def contents(goal, query=''):
            response = authed_client.get(f'/api/{root.id}/goals/{goal.id}/notes{query}')
            assert response.status_code == 200
            return [note['content'] for note in response.get_json()]

        group = ActivityGroup(id=str(uuid.uuid4()), root_id=root.id, name='Courses')
        db_session.add(group)
        db_session.flush()
        sample_activity_definition.group_id = group.id
        add_note('before', created - timedelta(days=11))
        add_note('at creation', created)
        add_note('after', created + timedelta(hours=1))
        link_to(child)

        assert contents(child) == ['after', 'at creation']
        # A child's activity counts from the child's creation, however old the parent is.
        assert contents(parent, '?include_descendants=true') == ['after', 'at creation']

        # The parent's own link reaches back to the parent's creation; the child's view is unchanged.
        link_to(parent)
        assert contents(parent) == ['after', 'at creation', 'before']
        assert contents(parent, '?include_descendants=true') == ['after', 'at creation', 'before']
        assert contents(child) == ['after', 'at creation']

        # Linking one past activity by hand is a deliberate choice, so its notes show whatever their date.
        db_session.execute(activity_instance_goal_associations.insert().values(
            activity_instance_id=sample_activity_instance.id, goal_id=child.id))
        db_session.commit()
        db_session.expire_all()
        assert contents(child) == ['after', 'at creation', 'before']

    def test_create_note_rejects_quick_session(self, authed_client, db_session, sample_ultimate_goal, sample_activity_definition):
        root_id = sample_ultimate_goal.id
        create_response = authed_client.post(
            f'/api/{root_id}/sessions/quick-complete',
            json={'activity_instances': [{'activity_definition_id': sample_activity_definition.id}]},
        )
        assert create_response.status_code == 201
        session = create_response.get_json()

        response = authed_client.post(
            f'/api/{root_id}/notes',
            json={
                'content': 'Should fail',
                'context_type': 'session',
                'context_id': session['id'],
                'session_id': session['id'],
            }
        )

        assert response.status_code == 400
        assert 'Quick sessions do not support notes' in response.get_json()['error']
