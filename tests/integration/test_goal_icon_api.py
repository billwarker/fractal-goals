import uuid
import pytest
from models import GoalLevel


@pytest.mark.integration
class TestGoalIconApi:
    def test_create_update_and_clear_goal_icon(self, authed_client, sample_goal_hierarchy):
        root_id = sample_goal_hierarchy['ultimate'].id
        parent_id = sample_goal_hierarchy['mid_term'].id

        created = authed_client.post(
            f'/api/{root_id}/goals',
            json={
                'name': 'Custom Shape Goal',
                'type': 'ShortTermGoal',
                'parent_id': parent_id,
                'icon': 'impossible-cube',
            },
        )
        assert created.status_code == 201
        goal = created.get_json()
        assert goal['icon'] == 'impossible-cube'

        updated = authed_client.put(
            f'/api/{root_id}/goals/{goal["id"]}',
            json={'icon': 'penrose-tribar'},
        )
        assert updated.status_code == 200
        assert updated.get_json()['icon'] == 'penrose-tribar'

        cleared = authed_client.put(
            f'/api/{root_id}/goals/{goal["id"]}',
            json={'icon': None},
        )
        assert cleared.status_code == 200
        assert cleared.get_json()['icon'] is None

    def test_invalid_goal_icon_rejected(self, authed_client, sample_goal_hierarchy):
        root_id = sample_goal_hierarchy['ultimate'].id
        goal_id = sample_goal_hierarchy['short_term'].id

        response = authed_client.put(
            f'/api/{root_id}/goals/{goal_id}',
            json={'icon': 'not-a-shape'},
        )
        assert response.status_code == 400

    def test_root_goal_icon_syncs_bidirectionally_with_root_goal_level(self, authed_client, db_session, sample_goal_hierarchy):
        root_goal = sample_goal_hierarchy['ultimate']
        root_id = root_goal.id
        system_ultimate = db_session.query(GoalLevel).filter_by(name='Ultimate Goal', owner_id=None, deleted_at=None).first()
        if not system_ultimate:
            system_ultimate = GoalLevel(
                id=str(uuid.uuid4()),
                name='Ultimate Goal',
                rank=0,
                color='#4f9cf9',
                secondary_color='#102235',
                icon='twelve-point-star',
            )
            db_session.add(system_ultimate)
            db_session.flush()
        root_goal.level_id = system_ultimate.id
        db_session.commit()

        # Updating the root goal's icon updates the fractal-scoped root GoalLevel.
        updated_root = authed_client.put(
            f'/api/{root_id}/goals/{root_id}',
            json={'icon': 'impossible-ring'},
        )
        assert updated_root.status_code == 200
        assert updated_root.get_json()['icon'] == 'impossible-ring'

        levels_res = authed_client.get(f'/api/goal-levels?root_id={root_id}')
        assert levels_res.status_code == 200
        ultimate_level = next(lvl for lvl in levels_res.get_json() if lvl['name'] == 'Ultimate Goal')
        assert ultimate_level['icon'] == 'impossible-ring'
        assert ultimate_level['root_id'] == root_id

        # Updating that fractal-scoped root GoalLevel in Settings updates the root goal's icon.
        updated_level = authed_client.put(
            f'/api/goal-levels/{ultimate_level["id"]}',
            json={'icon': 'cube-star', 'root_id': root_id},
        )
        assert updated_level.status_code == 200
        assert updated_level.get_json()['icon'] == 'cube-star'

        fetched_root = authed_client.get(f'/api/{root_id}/goals/{root_id}')
        assert fetched_root.status_code == 200
        assert fetched_root.get_json()['icon'] == 'cube-star'
