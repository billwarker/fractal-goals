"""No account reaches another's records: every API route that names one, called by someone else, refuses.

The owner is the browser fixture's showcase account (scripts/browser_showcase_seed.py) with one of each
record it lacks; the caller is another, ordinary account. Every route whose path names an owned record is
called with the owner's ids: reads, and writes with a body that passes validation (from the published
OpenAPI document, or a hand-written one below), so the ownership check itself is what answers. Each must
refuse (403 or 404) and echo nothing of the owner's.

A new route whose path takes a kind of id this test doesn't know fails until the id is added here (or,
for one that can't be made here, listed in NOT_MADE_HERE with where its check lives).
"""
import datetime
import json
import re
import uuid
from pathlib import Path

import pytest

from config import config
from models import (
    ActivityTagDefinition, ActivityTagFamily, AgentProposal, AgentTaskBrief, AnalyticsQueryProfile, CalendarPeriod,
    Goal, GoalDeletion, GoalLevel, GoalSequenceTrack, MediaAsset, NoteFilter, PageSurfaceLayout, StorageConnection, StorageUpload,
    SyncConflict, User, UserDevice,
)
from scripts.browser_showcase_seed import SHOWCASE_ROOT_ID, seed_showcase
from tests.conftest import session_headers_for

OPENAPI = json.loads((Path(__file__).resolve().parents[2] / 'docs/api/openapi.json').read_text())
SCHEMAS = OPENAPI['components']['schemas']
REFUSED = {403, 404}

# Routes about the caller's own account, the operators' console, or the service itself: nothing of
# another account's is named in the path.
NOT_ABOUT_OTHERS = re.compile(r'^/api/(admin|auth|storage/<provider>|agent/internal/oauth)|/readyz|/healthz')

# Ids no test fixture can make, each with where the refusal is checked instead.
NOT_MADE_HERE = {
    'conversation_id': 'AgentEmbeddedService.get_conversation and send_embedded_agent_message filter by user_id',
    'grant_id': 'AgentAccessService.revoke_grant filters by user_id',
    'invite_id': 'admin only (require_admin)',
    'signup_id': 'admin only (require_admin)',
}

# Paths whose arguments aren't records anyone owns.
NOT_OWNED = {'provider', 'plan_date'}


def _resolve(schema):
    while isinstance(schema, dict) and '$ref' in schema:
        schema = SCHEMAS[schema['$ref'].split('/')[-1]]
    if isinstance(schema, dict) and ('anyOf' in schema or 'oneOf' in schema):
        options = [s for s in schema.get('anyOf', schema.get('oneOf')) if _resolve(s).get('type') != 'null']
        return _resolve(options[0]) if options else {}
    if isinstance(schema, dict) and 'allOf' in schema:
        merged = {'properties': {}, 'required': []}
        for part in map(_resolve, schema['allOf']):
            merged['properties'].update(part.get('properties', {}))
            merged['required'] += part.get('required', [])
        return merged
    return schema or {}


ID_FIELDS = {'goal': 'goal_id', 'parent': 'goal_id', 'parent_goal': 'goal_id', 'session': 'session_id',
             'note': 'note_id', 'activity': 'activity_id', 'activity_definition': 'activity_id',
             'definition': 'definition_id', 'group': 'group_id', 'template': 'template_id',
             'session_template': 'template_id', 'program': 'program_id', 'day': 'day_id', 'block': 'block_id',
             'instance': 'instance_id', 'activity_instance': 'instance_id', 'circuit': 'circuit_id',
             'circuit_definition': 'circuit_id', 'run': 'run_id', 'family': 'family_id', 'track': 'track_id',
             'root': 'root_id', 'dashboard': 'dashboard_id', 'metric': 'metric_id', 'tag': 'definition_id',
             'target': 'definition_id', 'source': 'definition_id'}


def _value(name, schema, ids, depth=0):
    """A minimal valid value for a schema, naming the owner's records wherever it asks for an id."""
    schema = _resolve(schema)
    if 'enum' in schema:
        return schema['enum'][0]
    if schema.get('default') is not None:
        return schema['default']
    if name.endswith('_ids'):
        key = ID_FIELDS.get(name[:-4])
        return [ids[key]] * max(1, schema.get('minItems', 1)) if key in ids else []
    if name.endswith('_id'):
        return ids.get(ID_FIELDS.get(name[:-3]), str(uuid.uuid4()))
    kind = schema.get('type')
    if kind == 'string':
        return {'date': '2026-12-15', 'date-time': '2026-12-15T10:00:00Z'}.get(schema.get('format'), 'Sweep')
    if kind in ('integer', 'number'):
        return max(1, schema.get('minimum', 1))
    if kind == 'boolean':
        return True
    if kind == 'array':
        return [_value(name, schema.get('items', {}), ids, depth + 1)] if schema.get('minItems') else []
    if kind == 'object' or 'properties' in schema:
        props = schema.get('properties', {})
        return {} if depth > 4 else {k: _value(k, props.get(k, {}), ids, depth + 1) for k in schema.get('required', [])}
    return 'Sweep'


def _hand_bodies(ids):
    """Bodies the published schemas don't describe fully enough to pass validation."""
    day = '2026-12-15'
    tag = ids['definition_id']
    return {
        ('POST', '/api/<root_id>/activity-instances'): {'activity_definition_id': ids['activity_id'], 'session_id': ids['session_id']},
        ('POST', '/api/<root_id>/activity-tags/merge'): {'source_ids': [tag], 'target_id': tag, 'versions': {tag: 1}},
        ('POST', '/api/<root_id>/activity-tags/merge-preview'): {'source_ids': [tag], 'target_id': tag, 'versions': {tag: 1}},
        ('POST', '/api/<root_id>/calendar-periods'): {'name': 'x', 'kind': 'vacation', 'start_date': day, 'end_date': day},
        ('PATCH', '/api/<root_id>/circuit-runs/<run_id>/timing'): {'time_start': '2026-12-15T10:00:00Z'},
        ('POST', '/api/<root_id>/goals'): {'name': 'Intruder', 'type': 'LongTermGoal', 'parent_id': ids['root_id']},
        ('POST', '/api/<root_id>/media/uploads'): {'provider': 'dropbox', 'name': 'a.png', 'mime_type': 'image/png', 'size_bytes': 10},
        ('POST', '/api/<root_id>/notes'): {'content': 'Intruder', 'context_type': 'root', 'context_id': ids['root_id']},
        ('POST', '/api/<root_id>/programs'): {'name': 'Intruder', 'start_date': day, 'end_date': '2026-12-31'},
        ('PUT', '/api/<root_id>/programs/<program_id>/day-session-credits'): {
            'date': day, 'session_id': ids['session_id'], 'template_id': ids['template_id'],
            'disposition': 'credit', 'timezone': 'UTC'},
        ('PATCH', '/api/<root_id>/programs/<program_id>/day-statuses'): {'dates': [day], 'status': 'rest', 'timezone': 'UTC'},
        ('POST', '/api/<root_id>/programs/<program_id>/days/<day_id>/move'): {'source_date': day, 'target_date': '2026-12-16'},
        ('POST', '/api/<root_id>/programs/<program_id>/days/<day_id>/schedule'): {'date': day},
        ('POST', '/api/<root_id>/programs/<program_id>/days/<day_id>/unschedule'): {'date': day},
        ('POST', '/api/<root_id>/programs/<program_id>/goal-deadlines'): {'goal_id': ids['goal_id'], 'deadline': day},
        ('POST', '/api/<root_id>/sequence-tracks'): {'name': 'x', 'parent_goal_id': ids['root_id'], 'goal_ids': ids['two_goals']},
        ('POST', '/api/<root_id>/session-templates'): {'name': 'Intruder', 'template_data': {'sections': [{'name': 'A', 'activities': []}]}},
        ('POST', '/api/<root_id>/sessions'): {'name': 'Intruder', 'parent_ids': [ids['goal_id']], 'session_data': {}},
        ('POST', '/api/roots/<root_id>/dashboards'): {
            'name': 'x', 'layout': {'layout': {}, 'selected_window_id': 'w', 'version': 1, 'window_states': {}}},
        ('PUT', '/api/roots/<root_id>/dashboards/<dashboard_id>'): {'name': 'Renamed by an intruder'},
        ('POST', '/api/roots/<root_id>/page-surfaces'): {
            'name': 'x', 'page': 'goals', 'desktop_config': SURFACE,
            'mobile_config': SURFACE},
        ('PUT', '/api/<root_id>/activity-instances/<instance_id>/tags'): {'tag_ids': [tag]},
        ('PUT', '/api/<root_id>/activity-sets/<set_id>/tags'): {'tag_ids': [tag]},
        ('PATCH', '/api/<root_id>/circuit-runs/<run_id>/members/<member_id>/metrics'): {'metrics': []},
        ('PUT', '/api/<root_id>/goals/<goal_id>/associations/batch'): {'activity_ids': [ids['activity_id']], 'group_ids': []},
        ('PATCH', '/api/<root_id>/goals/<goal_id>/pause'): {'paused': True},
        ('PATCH', '/api/<root_id>/media/<asset_id>'): {'name': 'b.png'},
        ('PUT', '/api/<root_id>/media/uploads/<upload_id>'): b'chunk',
        ('PATCH', '/api/analytics/query-profiles/<profile_id>'): {'name': 'Renamed by an intruder'},
        ('PUT', '/api/roots/<root_id>/page-surfaces/<layout_id>'): {'name': 'Renamed by an intruder'},
    }


# Headers a route needs to get past validation.
HEADERS = {'/api/<root_id>/media/uploads/<upload_id>': {'Upload-Offset': '0'}}


# A page layout that passes validation: one tree panel (tests/unit/test_surface_config_validation.py).
SURFACE = {'version': 1, 'layout': {'type': 'grid', 'panels': [{'id': 'tree-1', 'x': 0, 'y': 0, 'w': 96, 'h': 48}]},
           'detail_panel': 'auto', 'panel_contents': {'tree-1': {'kind': 'tree', 'treeView': {}}}}

# Reads that need a query to get past validation.
QUERIES = {
    '/api/<root_id>/programs/<program_id>/day-read-model': {'start': '2026-12-01', 'end': '2026-12-31', 'timezone': 'UTC'},
    '/api/<root_id>/programs/calendar-feed': {'start': '2026-12-01', 'end': '2026-12-31', 'timezone': 'UTC'},
}


@pytest.fixture
def owner_records(app, client, db_session):
    """The showcase account's records, plus one of each kind its seed lacks; returns ids by path argument."""
    now = datetime.datetime.now(datetime.timezone.utc)
    db_session.add(GoalLevel(id='browser-ultimate-level', name='Ultimate Goal', rank=0, color='#000000', icon='circle'))
    db_session.commit()
    seed_showcase(db_session, now, config)
    db_session.commit()
    owner = db_session.get(User, 'sweep-admin')
    root = SHOWCASE_ROOT_ID
    headers = session_headers_for(owner)

    def made(method, path, body):
        response = client.open(f'/api/{path}', method=method, json=body, headers=headers)
        assert response.status_code < 300, (path, response.status_code, response.get_data(as_text=True)[:300])
        payload = response.get_json() or {}
        return payload.get('data', payload) if isinstance(payload, dict) else payload

    # Through the owner's own API, as the app makes them.
    circuit = made('POST', f'{root}/circuits', {
        'name': 'Warm-up circuit',
        'slots': [{'activity_definition_id': 'sweep-activity-scales'}, {'activity_definition_id': 'sweep-activity-comping'}]})
    session = made('POST', f'{root}/sessions', {'name': 'Circuit practice', 'template_id': 'sweep-template',
                                                 'session_start': (now - datetime.timedelta(minutes=20)).isoformat()})
    run = made('POST', f'{root}/sessions/{session["id"]}/circuit-runs', {'circuit_definition_id': circuit['id'], 'section_index': 0})
    group = made('POST', f'{root}/activity-groups', {'name': 'Owner group'})
    dashboard = made('POST', f'roots/{root}/dashboards', {'name': 'Owner view', 'kind': 'view', 'layout': {
        'type': 'analytics_view', 'version': 1,
        'profile': {'selectedCategory': 'activities', 'selectedVisualization': 'scatterPlot',
                    'selectedActivity': {'id': 'sweep-activity-scales'}}}})

    # Directly, where the API needs more than a test can give (a storage provider, the assistant).
    goal = db_session.query(Goal).filter(Goal.root_id == root, Goal.parent_id.isnot(None)).order_by(Goal.id).first()
    two_goals = [g.id for g in db_session.query(Goal).filter(Goal.parent_id == root).order_by(Goal.id).limit(2)]
    assert len(two_goals) == 2
    later = now + datetime.timedelta(days=1)
    family = ActivityTagFamily(id=str(uuid.uuid4()), root_id=root, name='Owner family')
    db_session.add(family)
    db_session.flush()
    tag = ActivityTagDefinition(id=str(uuid.uuid4()), root_id=root, name='Owner tag', family_id=family.id)
    connection = StorageConnection(id=str(uuid.uuid4()), user_id=owner.id, provider='dropbox', account_id='a',
                                   account_label='Owner Dropbox', status='disconnected')
    task = AgentTaskBrief(id=str(uuid.uuid4()), user_id=owner.id, root_id=root, request_text='Plan my week',
                          timezone='UTC', expires_at=later)
    db_session.add_all([
        tag, connection, task,
        NoteFilter(id=str(uuid.uuid4()), root_id=root, name='Owner filter', spec={}),
        PageSurfaceLayout(id=str(uuid.uuid4()), root_id=root, user_id=owner.id, page='goals', name='Owner layout',
                          desktop_config={}, mobile_config={}),
        AnalyticsQueryProfile(id=str(uuid.uuid4()), user_id=owner.id, name='Owner profile', query_spec={}),
        UserDevice(id=str(uuid.uuid4()), user_id=owner.id, platform='ios', name="Owner's iPhone", session_version=1),
        SyncConflict(id=str(uuid.uuid4()), owner_id=owner.id, root_id=root, entity_type='goal', entity_id=goal.id,
                     field='name'),
        CalendarPeriod(id=str(uuid.uuid4()), root_id=root, owner_id=owner.id, name='Owner trip',
                       start_date=now.date(), end_date=later.date()),
        GoalSequenceTrack(id=str(uuid.uuid4()), root_id=root, parent_goal_id=goal.parent_id),
    ])
    db_session.flush()
    db_session.add_all([
        MediaAsset(id=str(uuid.uuid4()), root_id=root, connection_id=connection.id, file_id='f', name='a.png',
                   mime_type='image/png', size_bytes=10),
        StorageUpload(id=str(uuid.uuid4()), root_id=root, connection_id=connection.id, provider_session='s',
                      name='a.png', mime_type='image/png', size_bytes=10, expires_at=later),
        AgentProposal(id=str(uuid.uuid4()), task_id=task.id, user_id=owner.id, root_id=root, revision=1,
                      proposal_hash='h', operations=[], expires_at=later),
    ])
    db_session.commit()

    def first(sql, **params):
        from sqlalchemy import text
        return db_session.execute(text(sql), params).scalar()

    deletion = GoalDeletion(root_id=root, goal_id=goal.id, user_id=owner.id, deleted_at=now.replace(tzinfo=None),
                            goal_ids=[goal.id], note_ids=[])
    db_session.add(deletion)
    db_session.commit()
    ids = {
        'deletion_id': deletion.id, 'root_id': root, 'goal_id': goal.id, 'two_goals': two_goals, 'session_id': session['id'],
        'note_id': first('select id from notes where root_id = :r order by id limit 1', r=root),
        'activity_id': 'sweep-activity-scales', 'definition_id': tag.id, 'group_id': group['id'],
        'template_id': 'sweep-template', 'program_id': 'sweep-program', 'dashboard_id': dashboard['id'],
        'instance_id': first('select id from activity_instances where root_id = :r order by id limit 1', r=root),
        'circuit_id': circuit['id'], 'run_id': run['id'], 'family_id': family.id,
        'asset_id': first('select id from media_assets where root_id = :r', r=root),
        'upload_id': first('select id from storage_uploads where root_id = :r', r=root),
        'filter_id': first('select id from note_filters where root_id = :r', r=root),
        'layout_id': first('select id from page_surface_layouts where root_id = :r', r=root),
        'profile_id': first('select id from analytics_query_profiles where user_id = :u', u=owner.id),
        'device_id': first('select id from user_devices where user_id = :u', u=owner.id),
        'conflict_id': first('select id from sync_conflicts where owner_id = :u', u=owner.id),
        'period_id': first('select id from calendar_periods where root_id = :r', r=root),
        'track_id': first('select id from goal_sequence_tracks where root_id = :r', r=root),
        'task_id': task.id,
        'proposal_id': first('select id from agent_proposals where task_id = :t', t=task.id),
        'level_id': first('select id from goal_levels where owner_id = :u order by id limit 1', u=owner.id),
        'metric_id': first('select id from fractal_metric_definitions where root_id = :r order by id limit 1', r=root)
        or first('select id from metric_definitions where root_id = :r order by id limit 1', r=root),
        'day_id': first('select id from program_days where program_id = :p order by id limit 1', p='sweep-program'),
        'block_id': first('select id from program_blocks where program_id = :p order by id limit 1', p='sweep-program'),
        'user_id': owner.id,
    }
    ids['round_id'] = first('select id from circuit_rounds where circuit_run_id = :r limit 1', r=run['id'])
    ids['member_id'] = first('select id from circuit_round_members where circuit_round_id = :r limit 1', r=ids['round_id'])
    ids['set_id'] = first('select s.id from activity_sets s join activity_instances i on i.id = s.activity_instance_id '
                          'where i.root_id = :r limit 1', r=root)
    ids['markers'] = {str(value) for key, value in ids.items() if isinstance(value, str) and key != 'root_id'}
    ids['markers'] |= {name for (name,) in db_session.query(Goal.name).filter(Goal.root_id == root)}
    return ids


def _path(rule, ids):
    path = rule
    for arg in re.findall(r'<(?:[^:<>]+:)?([^<>]+)>', rule):
        path = re.sub(r'<(?:[^:<>]+:)?' + arg + '>', str(ids.get(arg) or 'none'), path)
    return path


def test_no_route_reaches_another_accounts_records(app, client, owner_records, auth_headers):
    ids = owner_records
    hand = _hand_bodies(ids)
    let_through, echoed, unknown = [], [], set()
    for rule in sorted(app.url_map.iter_rules(), key=lambda r: r.rule):
        owned_args = set(rule.arguments) - NOT_OWNED
        if not rule.rule.startswith('/api') or not owned_args or NOT_ABOUT_OTHERS.search(rule.rule):
            continue
        if owned_args & set(NOT_MADE_HERE):
            continue
        missing = sorted(arg for arg in owned_args if not ids.get(arg))
        if missing:
            unknown.update(missing)
            continue
        for method in sorted(rule.methods - {'HEAD', 'OPTIONS'}):
            body = None
            if method not in ('GET', 'DELETE'):
                body = hand.get((method, rule.rule))
                if body is None:
                    op = OPENAPI['paths'].get(re.sub(r'<(?:[^:<>]+:)?([^<>]+)>', r'{\1}', rule.rule), {}).get(method.lower(), {})
                    schema = op.get('requestBody', {}).get('content', {}).get('application/json', {}).get('schema')
                    body = _value('', schema, ids) if schema else {}
            raw = isinstance(body, bytes)
            response = client.open(_path(rule.rule, ids), method=method, json=None if raw else body,
                                   data=body if raw else None, headers={**auth_headers, **HEADERS.get(rule.rule, {})},
                                   query_string=QUERIES.get(rule.rule) if method == 'GET' else None)
            text = response.get_data(as_text=True)
            in_path = {str(ids[arg]) for arg in rule.arguments if arg in ids}
            leaked = sorted(m for m in ids['markers'] if m and m not in in_path and m in text)
            if response.status_code not in REFUSED:
                let_through.append(f'{method} {rule.rule} -> {response.status_code} {text[:160]}')
            if leaked:
                echoed.append(f'{method} {rule.rule} echoed {leaked[:3]}')

    assert not unknown, f'Routes take ids this test can\'t make yet; add them to owner_records: {sorted(unknown)}'
    assert not echoed, 'Responses to another account carried the owner\'s records:\n' + '\n'.join(echoed)
    assert not let_through, 'Routes did not refuse another account (expected 403 or 404):\n' + '\n'.join(let_through)
