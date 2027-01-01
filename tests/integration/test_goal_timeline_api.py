import uuid
from datetime import datetime, timedelta, timezone

import pytest

from models import (
    ActivityInstance,
    ActivitySet,
    Goal,
    GoalLevel,
    GoalPauseInterval,
    MetricValue,
    Session,
    activity_goal_associations,
)


@pytest.fixture(params=['direct', 'bulk'], autouse=True)
def timeline_read_mode(request, monkeypatch):
    """Run the full timeline contract against individual and bulk root reads."""
    if request.param == 'direct':
        return
    from services.goal_timeline_service import GoalTimelineService
    from services.goal_history_read_model import GoalHistoryReadModel
    from services.goal_loading import load_fractal_goals_for_serialization
    original = GoalTimelineService.get_goal_timeline

    def bulk(self, root_id, goal_id, current_user_id, **kwargs):
        goals = load_fractal_goals_for_serialization(self.db_session, root_id)
        kwargs['history'] = GoalHistoryReadModel(self.db_session, root_id).preload(set(goals), goals_by_id=goals)
        kwargs['preloaded_goals_by_id'] = goals
        return original(self, root_id, goal_id, current_user_id, **kwargs)

    monkeypatch.setattr(GoalTimelineService, 'get_goal_timeline', bulk)


@pytest.mark.integration
class TestGoalTimelineApi:
    def test_timeline_includes_child_activity_completion_and_descendant_milestones(self, authed_client, db_session, sample_goal_hierarchy, sample_activity_definition):
        root_id = sample_goal_hierarchy['ultimate'].id
        parent_goal = sample_goal_hierarchy['mid_term']
        child_goal = sample_goal_hierarchy['short_term']

        association_response = authed_client.put(
            f'/api/{root_id}/goals/{child_goal.id}/associations/batch',
            json={
                'activity_ids': [sample_activity_definition.id],
                'group_ids': [],
            },
        )
        assert association_response.status_code == 200
        session = Session(
            owner_id=sample_goal_hierarchy['ultimate'].owner_id,
            id=str(uuid.uuid4()),
            root_id=root_id,
            name='Timeline Session',
            completed=True,
            completed_at=datetime.now(timezone.utc),
            created_at=datetime.now(timezone.utc),
        )
        instance = ActivityInstance(
            id=str(uuid.uuid4()),
            root_id=root_id,
            session_id=session.id,
            activity_definition_id=sample_activity_definition.id,
            completed=True,
            created_at=datetime.now(timezone.utc),
            time_start=datetime.now(timezone.utc),
            time_stop=datetime.now(timezone.utc),
            duration_seconds=300,
            data={},
        )
        activity_set = ActivitySet(
            id=str(uuid.uuid4()),
            activity_instance_id=instance.id,
            sort_order=0,
            status='completed',
        )
        metric_value = MetricValue(
            activity_instance_id=instance.id,
            activity_set_id=activity_set.id,
            metric_definition_id=sample_activity_definition.metric_definitions[0].id,
            value=135,
        )
        milestone = Goal(
            id=str(uuid.uuid4()),
            root_id=root_id,
            parent_id=child_goal.id,
            owner_id=sample_goal_hierarchy['ultimate'].owner_id,
            name='First clean rep',
            completed=True,
            completion_source='condition',
            completed_at=datetime.now(timezone.utc),
            created_at=datetime.now(timezone.utc),
        )
        db_session.add_all([session, instance, activity_set, metric_value, milestone])
        db_session.commit()

        response = authed_client.get(
            f'/api/{root_id}/goals/{parent_goal.id}/timeline?types=activity,child_goal'
        )

        assert response.status_code == 200
        entries = response.get_json()['entries']
        assert any(entry['event_type'] == 'activity.completed' and entry['entity_id'] == instance.id for entry in entries)
        assert any(entry['event_type'] == 'activity.associated' and entry['entity_id'] == sample_activity_definition.id for entry in entries)
        assert any(entry['event_type'] == 'goal.completed' and entry['entity_id'] == milestone.id for entry in entries)
        activity_entry = next(entry for entry in entries if entry['entity_id'] == instance.id)
        assert activity_entry['type'] == 'activity'
        assert activity_entry['relationship'] == 'descendant'
        assert activity_entry['source_goal_id'] == child_goal.id
        assert activity_entry['payload']['activity_definition']['id'] == sample_activity_definition.id
        assert any(
            metric['name'] == 'Weight'
            for metric in activity_entry['payload']['activity_definition']['metric_definitions']
        )
        assert activity_entry['payload']['sets'][0]['metrics'][0]['metric_id'] == sample_activity_definition.metric_definitions[0].id

    def test_timeline_keeps_immutable_disassociation_history(
        self,
        authed_client,
        sample_goal_hierarchy,
        sample_activity_definition,
    ):
        root_id = sample_goal_hierarchy['ultimate'].id
        goal_id = sample_goal_hierarchy['short_term'].id
        endpoint = f'/api/{root_id}/goals/{goal_id}/associations/batch'

        associated = authed_client.put(endpoint, json={
            'activity_ids': [sample_activity_definition.id],
            'group_ids': [],
        })
        disassociated = authed_client.put(endpoint, json={
            'activity_ids': [],
            'group_ids': [],
        })
        assert associated.status_code == 200
        assert disassociated.status_code == 200

        response = authed_client.get(
            f'/api/{root_id}/goals/{goal_id}/timeline?types=activity&include_children=false'
        )
        assert response.status_code == 200
        association_events = [
            entry for entry in response.get_json()['entries']
            if entry['entity_id'] == sample_activity_definition.id
        ]
        assert [entry['event_type'] for entry in association_events] == [
            'activity.disassociated',
            'activity.associated',
        ]
        assert {
            entry['payload']['activity_name'] for entry in association_events
        } == {sample_activity_definition.name}

    def test_timeline_includes_parent_inherited_activity_when_enabled(self, authed_client, db_session, sample_goal_hierarchy, sample_activity_definition):
        root_id = sample_goal_hierarchy['ultimate'].id
        parent_goal = sample_goal_hierarchy['mid_term']
        child_goal = sample_goal_hierarchy['short_term']
        child_goal.inherit_parent_activities = True

        db_session.execute(
            activity_goal_associations.insert().values(
                activity_id=sample_activity_definition.id,
                goal_id=parent_goal.id,
            )
        )
        session = Session(
            owner_id=sample_goal_hierarchy['ultimate'].owner_id,
            id=str(uuid.uuid4()),
            root_id=root_id,
            name='Parent Inherited Session',
            completed=True,
            completed_at=datetime.now(timezone.utc),
            created_at=datetime.now(timezone.utc),
        )
        instance = ActivityInstance(
            id=str(uuid.uuid4()),
            root_id=root_id,
            session_id=session.id,
            activity_definition_id=sample_activity_definition.id,
            completed=True,
            created_at=datetime.now(timezone.utc),
            time_start=datetime.now(timezone.utc),
            time_stop=datetime.now(timezone.utc),
            duration_seconds=180,
            data={},
        )
        db_session.add_all([session, instance])
        db_session.commit()

        response = authed_client.get(
            f'/api/{root_id}/goals/{child_goal.id}/timeline?types=activity'
        )

        assert response.status_code == 200
        entries = response.get_json()['entries']
        activity_entry = next(entry for entry in entries if entry['entity_id'] == instance.id)
        assert activity_entry['relationship'] == 'parent_inherited'
        assert activity_entry['source_goal_id'] == parent_goal.id

    def test_timeline_respects_type_filter(self, authed_client, db_session, sample_goal_hierarchy):
        root_id = sample_goal_hierarchy['ultimate'].id
        child_goal = sample_goal_hierarchy['short_term']
        child_goal.completed = True
        child_goal.completed_at = datetime.now(timezone.utc)
        db_session.commit()

        response = authed_client.get(
            f'/api/{root_id}/goals/{sample_goal_hierarchy["mid_term"].id}/timeline?types=child_goal'
        )

        assert response.status_code == 200
        entries = response.get_json()['entries']
        assert entries
        assert {entry['type'] for entry in entries} == {'child_goal'}
        assert {'goal.created', 'goal.completed'} <= {entry['event_type'] for entry in entries}

    def test_timeline_includes_self_goal_lifecycle_events(self, authed_client, db_session, sample_goal_hierarchy):
        root_id = sample_goal_hierarchy['ultimate'].id
        goal = sample_goal_hierarchy['short_term']
        goal.created_at = datetime(2026, 5, 1, 12, 0, tzinfo=timezone.utc)
        goal.completed = True
        goal.completed_at = datetime(2026, 5, 7, 18, 30, tzinfo=timezone.utc)
        db_session.commit()

        response = authed_client.get(
            f'/api/{root_id}/goals/{goal.id}/timeline?types=goal_lifecycle&include_children=false'
        )

        assert response.status_code == 200
        entries = response.get_json()['entries']
        assert {entry['type'] for entry in entries} == {'goal_lifecycle'}
        self_events = {entry['event_type']: entry for entry in entries}
        assert self_events['goal.created']['entity_id'] == goal.id
        assert self_events['goal.created']['relationship'] == 'self'
        assert self_events['goal.completed']['entity_id'] == goal.id
        assert self_events['goal.completed']['relationship'] == 'self'

    def test_timeline_includes_goal_pause_and_resume_events(self, authed_client, db_session, sample_goal_hierarchy):
        root_id = sample_goal_hierarchy['ultimate'].id
        parent_goal = sample_goal_hierarchy['mid_term']
        child_goal = sample_goal_hierarchy['short_term']
        interval = GoalPauseInterval(
            goal_id=child_goal.id,
            root_id=root_id,
            paused_at=datetime(2026, 5, 4, 9, 0, tzinfo=timezone.utc),
            resumed_at=datetime(2026, 5, 5, 10, 15, tzinfo=timezone.utc),
        )
        db_session.add(interval)
        db_session.commit()

        response = authed_client.get(
            f'/api/{root_id}/goals/{parent_goal.id}/timeline?types=goal_lifecycle'
        )

        assert response.status_code == 200
        entries = response.get_json()['entries']
        paused = next(entry for entry in entries if entry['event_type'] == 'goal.paused')
        resumed = next(entry for entry in entries if entry['event_type'] == 'goal.resumed')
        assert paused['type'] == 'goal_lifecycle'
        assert paused['entity_id'] == child_goal.id
        assert paused['relationship'] == 'descendant'
        assert paused['payload']['pause_interval_id'] == interval.id
        assert resumed['entity_id'] == child_goal.id
        assert resumed['payload']['pause_interval_id'] == interval.id

    def test_descendant_lifecycle_uses_effective_child_goal_level_style(
        self,
        authed_client,
        db_session,
        sample_goal_hierarchy,
        test_user,
    ):
        root_id = sample_goal_hierarchy['ultimate'].id
        parent_goal = sample_goal_hierarchy['mid_term']
        child_goal = sample_goal_hierarchy['short_term']
        system_short_level = GoalLevel(
            id=str(uuid.uuid4()),
            name='Short Term Goal',
            rank=3,
            color='#111111',
            secondary_color='#222222',
            icon='circle',
        )
        root_short_level = GoalLevel(
            id=str(uuid.uuid4()),
            name='Short Term Goal',
            rank=3,
            color='#00a8c8',
            secondary_color='#003947',
            icon='hexagon',
            owner_id=test_user.id,
            root_id=root_id,
        )
        child_goal.level_id = system_short_level.id
        child_goal.description = 'Specific child goal'
        child_goal.track_activities = False
        child_goal.completed = False
        child_goal.manually_uncompleted_at = datetime(2026, 7, 7, 13, 1, tzinfo=timezone.utc)
        db_session.add_all([system_short_level, root_short_level])
        db_session.commit()

        response = authed_client.get(
            f'/api/{root_id}/goals/{parent_goal.id}/timeline?types=goal_lifecycle'
        )

        assert response.status_code == 200
        entries = response.get_json()['entries']
        uncompleted = next(entry for entry in entries if entry['event_type'] == 'goal.uncompleted')
        assert uncompleted['entity_id'] == child_goal.id
        assert uncompleted['relationship'] == 'descendant'
        assert uncompleted['payload']['level_name'] == 'Short Term Goal'
        assert uncompleted['payload']['level_style_source'] == 'effective'
        assert uncompleted['payload']['level']['icon'] == 'hexagon'
        assert uncompleted['payload']['level']['color'] == '#00a8c8'
        assert uncompleted['payload']['level']['secondary_color'] == '#003947'
        assert uncompleted['payload']['level_characteristics']['icon'] == 'hexagon'
        assert uncompleted['payload']['is_smart'] is True

    def test_timeline_includes_latest_manual_uncompletion(self, authed_client, db_session, sample_goal_hierarchy):
        root_id = sample_goal_hierarchy['ultimate'].id
        goal = sample_goal_hierarchy['short_term']
        goal.completed = False
        goal.completed_at = None
        goal.manually_uncompleted_at = datetime(2026, 5, 8, 14, 45, tzinfo=timezone.utc)
        db_session.commit()

        response = authed_client.get(
            f'/api/{root_id}/goals/{goal.id}/timeline?types=goal_lifecycle&include_children=false'
        )

        assert response.status_code == 200
        entries = response.get_json()['entries']
        assert any(
            entry['event_type'] == 'goal.uncompleted'
            and entry['entity_id'] == goal.id
            and entry['relationship'] == 'self'
            for entry in entries
        )

    def test_timeline_can_exclude_children(self, authed_client, sample_goal_hierarchy):
        root_id = sample_goal_hierarchy['ultimate'].id
        response = authed_client.get(
            f'/api/{root_id}/goals/{sample_goal_hierarchy["mid_term"].id}/timeline?types=child_goal&include_children=false'
        )

        assert response.status_code == 200
        assert response.get_json()['entries'] == []

    def test_goal_lifecycle_can_exclude_children(self, authed_client, sample_goal_hierarchy):
        root_id = sample_goal_hierarchy['ultimate'].id
        goal_id = sample_goal_hierarchy['mid_term'].id
        response = authed_client.get(
            f'/api/{root_id}/goals/{goal_id}/timeline?types=goal_lifecycle&include_children=false'
        )

        assert response.status_code == 200
        entries = response.get_json()['entries']
        assert entries
        assert {entry['entity_id'] for entry in entries} == {goal_id}

    def test_paused_goal_excludes_inherited_parent_activity_evidence_but_keeps_other_events(
        self,
        authed_client,
        db_session,
        sample_goal_hierarchy,
        sample_activity_definition,
    ):
        root_id = sample_goal_hierarchy['ultimate'].id
        parent_goal = sample_goal_hierarchy['mid_term']
        child_goal = sample_goal_hierarchy['short_term']
        now = datetime.now(timezone.utc)
        parent_goal.created_at = now - timedelta(days=10)
        child_goal.created_at = now - timedelta(days=5)
        child_goal.inherit_parent_activities = True
        child_goal.paused = True
        child_goal.paused_at = now - timedelta(days=3)

        association_response = authed_client.put(
            f'/api/{root_id}/goals/{parent_goal.id}/associations/batch',
            json={
                'activity_ids': [sample_activity_definition.id],
                'group_ids': [],
            },
        )
        assert association_response.status_code == 200

        pause_interval = GoalPauseInterval(
            goal_id=child_goal.id,
            root_id=root_id,
            paused_at=now - timedelta(days=3),
            resumed_at=None,
        )
        session = Session(
            owner_id=sample_goal_hierarchy['ultimate'].owner_id,
            id=str(uuid.uuid4()),
            root_id=root_id,
            name='While Paused Session',
            completed=True,
            completed_at=now - timedelta(days=1),
            created_at=now - timedelta(days=1),
        )
        instance = ActivityInstance(
            id=str(uuid.uuid4()),
            root_id=root_id,
            session_id=session.id,
            activity_definition_id=sample_activity_definition.id,
            completed=True,
            created_at=now - timedelta(days=1),
            time_start=now - timedelta(days=1),
            time_stop=now - timedelta(days=1) + timedelta(minutes=20),
            duration_seconds=1200,
            data={},
        )
        db_session.add_all([pause_interval, session, instance])
        db_session.commit()

        timeline_res = authed_client.get(
            f'/api/{root_id}/goals/{child_goal.id}/timeline?types=activity,goal_lifecycle'
        )
        assert timeline_res.status_code == 200
        timeline_entries = timeline_res.get_json()['entries']
        assert not any(entry['event_type'] == 'activity.completed' for entry in timeline_entries)
        assert any(
            entry['event_type'] == 'activity.associated'
            and entry['entity_id'] == sample_activity_definition.id
            for entry in timeline_entries
        )
        assert any(
            entry['event_type'] == 'goal.paused'
            and entry['entity_id'] == child_goal.id
            for entry in timeline_entries
        )

        heatmap_res = authed_client.get(
            f'/api/{root_id}/goals/{child_goal.id}/activity-heatmap'
        )
        assert heatmap_res.status_code == 200
        heatmap = heatmap_res.get_json()
        assert heatmap['total_activities'] == 0
        assert heatmap['total_duration_seconds'] == 0
        assert heatmap['work_days'] == 0
        assert heatmap['total_events'] >= 2

        entries_res = authed_client.get(
            f'/api/{root_id}/goals/{child_goal.id}/activity-heatmap?view=entries&metric=events'
        )
        assert entries_res.status_code == 200
        paged_entries = entries_res.get_json()['entries']
        assert not any(entry['event_type'] == 'activity.completed' for entry in paged_entries)
        assert any(entry['event_type'] == 'activity.associated' for entry in paged_entries)
        assert any(entry['event_type'] == 'goal.paused' for entry in paged_entries)

    def test_resumed_goal_excludes_inherited_activity_completed_during_past_pause(
        self,
        authed_client,
        db_session,
        sample_goal_hierarchy,
        sample_activity_definition,
    ):
        root_id = sample_goal_hierarchy['ultimate'].id
        parent_goal = sample_goal_hierarchy['mid_term']
        child_goal = sample_goal_hierarchy['short_term']
        now = datetime.now(timezone.utc)
        parent_goal.created_at = now - timedelta(days=10)
        child_goal.created_at = now - timedelta(days=10)
        child_goal.inherit_parent_activities = True
        child_goal.paused = False

        db_session.execute(
            activity_goal_associations.insert().values(
                activity_id=sample_activity_definition.id,
                goal_id=parent_goal.id,
            )
        )
        pause_interval = GoalPauseInterval(
            goal_id=child_goal.id,
            root_id=root_id,
            paused_at=now - timedelta(days=6),
            resumed_at=now - timedelta(days=3),
        )
        session = Session(
            owner_id=sample_goal_hierarchy['ultimate'].owner_id,
            id=str(uuid.uuid4()),
            root_id=root_id,
            name='Resume Window Session',
            completed=True,
            completed_at=now - timedelta(days=1),
            created_at=now - timedelta(days=5),
        )
        during_pause = ActivityInstance(
            id=str(uuid.uuid4()),
            root_id=root_id,
            session_id=session.id,
            activity_definition_id=sample_activity_definition.id,
            completed=True,
            created_at=now - timedelta(days=4),
            time_start=now - timedelta(days=4),
            time_stop=now - timedelta(days=4) + timedelta(minutes=15),
            duration_seconds=900,
            data={},
        )
        after_resume = ActivityInstance(
            id=str(uuid.uuid4()),
            root_id=root_id,
            session_id=session.id,
            activity_definition_id=sample_activity_definition.id,
            completed=True,
            created_at=now - timedelta(days=1),
            time_start=now - timedelta(days=1),
            time_stop=now - timedelta(days=1) + timedelta(minutes=10),
            duration_seconds=600,
            data={},
        )
        db_session.add_all([pause_interval, session, during_pause, after_resume])
        db_session.commit()

        timeline_res = authed_client.get(
            f'/api/{root_id}/goals/{child_goal.id}/timeline?types=activity'
        )
        assert timeline_res.status_code == 200
        completed_ids = [
            entry['entity_id']
            for entry in timeline_res.get_json()['entries']
            if entry['event_type'] == 'activity.completed'
        ]
        assert completed_ids == [after_resume.id]

        entries_res = authed_client.get(
            f'/api/{root_id}/goals/{child_goal.id}/activity-heatmap?view=entries&metric=activities'
        )
        assert entries_res.status_code == 200
        paged_ids = [entry['entity_id'] for entry in entries_res.get_json()['entries']]
        assert paged_ids == [after_resume.id]

    def test_paused_goal_excludes_direct_activity_evidence_but_keeps_association_and_pause_events(
        self,
        authed_client,
        db_session,
        sample_goal_hierarchy,
        sample_activity_definition,
    ):
        root_id = sample_goal_hierarchy['ultimate'].id
        goal = sample_goal_hierarchy['short_term']
        now = datetime.now(timezone.utc)
        goal.created_at = now - timedelta(days=5)
        goal.paused = True
        goal.paused_at = now - timedelta(days=3)

        association_response = authed_client.put(
            f'/api/{root_id}/goals/{goal.id}/associations/batch',
            json={
                'activity_ids': [sample_activity_definition.id],
                'group_ids': [],
            },
        )
        assert association_response.status_code == 200

        pause_interval = GoalPauseInterval(
            goal_id=goal.id,
            root_id=root_id,
            paused_at=now - timedelta(days=3),
            resumed_at=None,
        )
        session = Session(
            owner_id=sample_goal_hierarchy['ultimate'].owner_id,
            id=str(uuid.uuid4()),
            root_id=root_id,
            name='Direct While Paused Session',
            completed=True,
            completed_at=now - timedelta(days=1),
            created_at=now - timedelta(days=1),
        )
        instance = ActivityInstance(
            id=str(uuid.uuid4()),
            root_id=root_id,
            session_id=session.id,
            activity_definition_id=sample_activity_definition.id,
            completed=True,
            created_at=now - timedelta(days=1),
            time_start=now - timedelta(days=1),
            time_stop=now - timedelta(days=1) + timedelta(minutes=10),
            duration_seconds=600,
            data={},
        )
        db_session.add_all([pause_interval, session, instance])
        db_session.commit()

        timeline_res = authed_client.get(
            f'/api/{root_id}/goals/{goal.id}/timeline?types=activity,goal_lifecycle&include_children=false'
        )
        assert timeline_res.status_code == 200
        entries = timeline_res.get_json()['entries']
        assert not any(entry['event_type'] == 'activity.completed' for entry in entries)
        assert any(entry['event_type'] == 'activity.associated' for entry in entries)
        assert any(entry['event_type'] == 'goal.paused' for entry in entries)

        heatmap_res = authed_client.get(
            f'/api/{root_id}/goals/{goal.id}/activity-heatmap?include_children=false'
        )
        assert heatmap_res.status_code == 200
        assert heatmap_res.get_json()['total_activities'] == 0
