
import pytest
import json
import uuid

@pytest.mark.integration
class TestInheritedActivities:
    """Test recursive activity inheritance."""

    def test_recursive_activity_fetching(self, authed_client, sample_ultimate_goal):
        root_id = sample_ultimate_goal.id
        
        # 1. Create Hierarchy: Root -> Child -> Grandchild
        # Root is sample_ultimate_goal
        
        # Create Child (LongTermGoal)
        child_payload = {
            'name': 'Child Goal',
            'type': 'LongTermGoal',
            'parent_id': root_id
        }
        res = authed_client.post(f'/api/{root_id}/goals', json=child_payload)
        assert res.status_code == 201
        child_id = res.get_json()['id']
        
        # Create Grandchild (MidTermGoal)
        grandchild_payload = {
            'name': 'Grandchild Goal',
            'type': 'MidTermGoal',
            'parent_id': child_id
        }
        res = authed_client.post(f'/api/{root_id}/goals', json=grandchild_payload)
        assert res.status_code == 201
        grandchild_id = res.get_json()['id']
        
        # 2. Create Activities
        def create_activity(name):
            payload = {'name': name}
            res = authed_client.post(f'/api/{root_id}/activities', json=payload)
            assert res.status_code == 201
            return res.get_json()['id']

        act_root_id = create_activity('Root Activity')
        act_child_id = create_activity('Child Activity')
        act_grandchild_id = create_activity('Grandchild Activity')
        
        # 3. associate Activities
        # Link Root Activity to Root
        authed_client.post(f'/api/{root_id}/activities/{act_root_id}/goals', json={'goal_ids': [root_id]})
        
        # Link Child Activity to Child
        authed_client.post(f'/api/{root_id}/activities/{act_child_id}/goals', json={'goal_ids': [child_id]})
        
        # Link Grandchild Activity to Grandchild
        authed_client.post(f'/api/{root_id}/activities/{act_grandchild_id}/goals', json={'goal_ids': [grandchild_id]})
        
        # 4. Verify Fetching from ROOT
        res = authed_client.get(f'/api/{root_id}/goals/{root_id}/activities')
        assert res.status_code == 200
        data = res.get_json()
        
        ids = [a['id'] for a in data]
        assert act_root_id in ids
        assert act_child_id in ids
        assert act_grandchild_id in ids
        
        # Verify metadata
        root_act = next(a for a in data if a['id'] == act_root_id)
        assert not root_act.get('is_inherited', False)
        
        child_act = next(a for a in data if a['id'] == act_child_id)
        assert child_act['is_inherited'] is True
        assert child_act['source_goal_name'] == 'Child Goal'
        
        grandchild_act = next(a for a in data if a['id'] == act_grandchild_id)
        assert grandchild_act['is_inherited'] is True
        assert grandchild_act['source_goal_name'] == 'Grandchild Goal'
        
        # 5. Verify Fetching from CHILD
        res = authed_client.get(f'/api/{root_id}/goals/{child_id}/activities')
        data = res.get_json()
        ids = [a['id'] for a in data]
        
        assert act_child_id in ids # Direct
        assert act_grandchild_id in ids # Inherited
        assert act_root_id not in ids # Not inherited from parent
        
        child_act_self = next(a for a in data if a['id'] == act_child_id)
        assert not child_act_self.get('is_inherited', False)

    def test_duplicate_handling(self, authed_client, sample_ultimate_goal):
        """Test that direct associations retain inherited-child provenance when duplicated."""
        root_id = sample_ultimate_goal.id
        
        # Create Child
        child_payload = {'name': 'Child Goal', 'type': 'LongTermGoal', 'parent_id': root_id}
        child_id = authed_client.post(f'/api/{root_id}/goals', json=child_payload).get_json()['id']
        
        # Create Activity
        act_id = authed_client.post(f'/api/{root_id}/activities', json={'name': 'Shared Activity'}).get_json()['id']
        
        # Link to BOTH
        authed_client.post(f'/api/{root_id}/activities/{act_id}/goals', json={'goal_ids': [root_id, child_id]})
        
        # Fetch from Root
        res = authed_client.get(f'/api/{root_id}/goals/{root_id}/activities')
        data = res.get_json()
        
        activity = next(a for a in data if a['id'] == act_id)
        # Direct takes precedence for the primary state, but child provenance is retained.
        assert not activity.get('is_inherited', False)
        assert activity['has_direct_association'] is True
        assert activity['inherited_from_children'] is True
        assert activity['inherited_source_goal_names'] == ['Child Goal']
        assert activity['inherited_source_goal_ids'] == [child_id]
        assert activity['source_goal_name'] == 'Child Goal'
        assert activity['source_goal_id'] == child_id

    def test_parent_inheritance_when_flag_enabled(self, authed_client, sample_ultimate_goal):
        root_id = sample_ultimate_goal.id

        child_payload = {
            'name': 'Child Goal',
            'type': 'LongTermGoal',
            'parent_id': root_id,
            'inherit_parent_activities': True,
        }
        child_id = authed_client.post(f'/api/{root_id}/goals', json=child_payload).get_json()['id']

        act_root_id = authed_client.post(
            f'/api/{root_id}/activities',
            json={'name': 'Root Activity'},
        ).get_json()['id']
        authed_client.post(f'/api/{root_id}/activities/{act_root_id}/goals', json={'goal_ids': [root_id]})

        res = authed_client.get(f'/api/{root_id}/goals/{child_id}/activities')
        assert res.status_code == 200

        activity = next(a for a in res.get_json() if a['id'] == act_root_id)
        assert activity['has_direct_association'] is False
        assert activity['is_inherited'] is True
        assert activity['inherited_from_parent'] is True
        assert activity['source_goal_name'] == sample_ultimate_goal.name
        assert activity['source_goal_id'] == root_id

    def test_parent_inheritance_flag_disabled_by_default(self, authed_client, sample_ultimate_goal):
        root_id = sample_ultimate_goal.id

        child_payload = {
            'name': 'Child Goal',
            'type': 'LongTermGoal',
            'parent_id': root_id,
        }
        child_id = authed_client.post(f'/api/{root_id}/goals', json=child_payload).get_json()['id']

        act_root_id = authed_client.post(
            f'/api/{root_id}/activities',
            json={'name': 'Root Activity'},
        ).get_json()['id']
        authed_client.post(f'/api/{root_id}/activities/{act_root_id}/goals', json={'goal_ids': [root_id]})

        res = authed_client.get(f'/api/{root_id}/goals/{child_id}/activities')
        assert res.status_code == 200
        ids = [activity['id'] for activity in res.get_json()]
        assert act_root_id not in ids

    def test_parent_inheritance_does_not_walk_grandparents(self, authed_client, sample_ultimate_goal):
        root_id = sample_ultimate_goal.id

        child_id = authed_client.post(
            f'/api/{root_id}/goals',
            json={'name': 'Child Goal', 'type': 'LongTermGoal', 'parent_id': root_id},
        ).get_json()['id']
        grandchild_id = authed_client.post(
            f'/api/{root_id}/goals',
            json={
                'name': 'Grandchild Goal',
                'type': 'MidTermGoal',
                'parent_id': child_id,
                'inherit_parent_activities': True,
            },
        ).get_json()['id']

        act_root_id = authed_client.post(
            f'/api/{root_id}/activities',
            json={'name': 'Root Activity'},
        ).get_json()['id']
        act_child_id = authed_client.post(
            f'/api/{root_id}/activities',
            json={'name': 'Child Activity'},
        ).get_json()['id']

        authed_client.post(f'/api/{root_id}/activities/{act_root_id}/goals', json={'goal_ids': [root_id]})
        authed_client.post(f'/api/{root_id}/activities/{act_child_id}/goals', json={'goal_ids': [child_id]})

        res = authed_client.get(f'/api/{root_id}/goals/{grandchild_id}/activities')
        assert res.status_code == 200

        ids = [activity['id'] for activity in res.get_json()]
        assert act_child_id in ids
        assert act_root_id not in ids

    def test_parent_inheritance_duplicate_handling(self, authed_client, sample_ultimate_goal):
        root_id = sample_ultimate_goal.id

        child_id = authed_client.post(
            f'/api/{root_id}/goals',
            json={
                'name': 'Child Goal',
                'type': 'LongTermGoal',
                'parent_id': root_id,
                'inherit_parent_activities': True,
            },
        ).get_json()['id']

        act_id = authed_client.post(
            f'/api/{root_id}/activities',
            json={'name': 'Shared Activity'},
        ).get_json()['id']
        authed_client.post(f'/api/{root_id}/activities/{act_id}/goals', json={'goal_ids': [root_id, child_id]})

        res = authed_client.get(f'/api/{root_id}/goals/{child_id}/activities')
        assert res.status_code == 200

        activity = next(a for a in res.get_json() if a['id'] == act_id)
        assert activity['has_direct_association'] is True
        assert activity['is_inherited'] is False
        assert activity['inherited_from_parent'] is True
        assert activity['source_goal_name'] == sample_ultimate_goal.name
        assert activity['source_goal_id'] == root_id


@pytest.mark.integration
def test_sources_name_each_way_an_activity_reaches_a_goal(authed_client, db_session, sample_goal_hierarchy):
    """A group linked on a grandchild rolls up through subgroups to the root; it is not the root's own group."""
    from models import ActivityGroup

    root = sample_goal_hierarchy['ultimate']
    grandchild = sample_goal_hierarchy['mid_term']
    push = ActivityGroup(id=str(uuid.uuid4()), root_id=root.id, name='Push')
    horizontal = ActivityGroup(id=str(uuid.uuid4()), root_id=root.id, name='Horizontal', parent_id=push.id)
    db_session.add_all([push, horizontal])
    db_session.commit()
    pike = authed_client.post(f'/api/{root.id}/activities', json={'name': 'Pike Push Ups', 'group_id': horizontal.id}).get_json()['id']
    direct = authed_client.post(f'/api/{root.id}/activities', json={'name': 'Wall Walks'}).get_json()['id']
    assert authed_client.post(f'/api/{root.id}/goals/{grandchild.id}/activity-groups/{push.id}').status_code in (200, 201)
    assert authed_client.post(f'/api/{root.id}/activities/{direct}/goals', json={'goal_ids': [root.id]}).status_code == 200

    entries = {item['id']: item for item in authed_client.get(f'/api/{root.id}/goals/{root.id}/activities').get_json()}
    assert entries[pike]['from_linked_group'] is False
    assert entries[pike]['has_direct_link'] is False
    assert entries[pike]['sources'] == [{
        'kind': 'descendant_group', 'goal_id': grandchild.id, 'goal_name': grandchild.name,
        'group_id': push.id, 'group_name': 'Push',
    }]
    assert entries[direct]['has_direct_link'] is True
    assert entries[direct]['sources'] == [{'kind': 'direct'}]

    own = {item['id']: item for item in authed_client.get(f'/api/{root.id}/goals/{grandchild.id}/activities').get_json()}
    assert own[pike]['from_linked_group'] is True and own[pike]['has_direct_association'] is True
    assert own[pike]['has_direct_link'] is False
    assert own[pike]['sources'] == [{'kind': 'own_group', 'group_id': push.id, 'group_name': 'Push'}]
