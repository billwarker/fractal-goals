import json
from pathlib import Path

import pytest

from services.session_plan_capture import capture_activity, capture_circuit
from services.session_structure import replace_template_sections

CASES = json.loads((Path(__file__).parents[2] / 'fixtures' / 'plan_capture_cases.json').read_text())
ACTIVE_TAGS = set(CASES['active_tags'])


def _columns(definition):
    return {
        (metric, split): lambda _value: True
        for metric in definition['metrics']
        for split in definition['splits'] or [None]
    }


def _capture(logged, planned=None, *, has_sets=True, metrics=('weight',)):
    return capture_activity(
        logged, planned, has_sets=has_sets, active_tags=ACTIVE_TAGS,
        columns=_columns({'metrics': metrics, 'splits': []}),
    )


def _value(value, metric='weight'):
    return {'metric_id': metric, 'split_id': None, 'value': value}


@pytest.mark.parametrize('case', CASES['activities'], ids=lambda case: case['name'])
def test_activity_capture_matches_the_web_copy(case):
    assert capture_activity(
        case['logged'], None, has_sets=case['definition']['has_sets'],
        columns=_columns(case['definition']), active_tags=ACTIVE_TAGS,
    ) == case['expected']


@pytest.mark.parametrize('case', CASES['circuits'], ids=lambda case: case['name'])
def test_circuit_capture_matches_the_web_copy(case):
    assert capture_circuit(
        case['logged'], None, active_tags=ACTIVE_TAGS,
        columns_by_slot={slot['id']: _columns(slot['definition']) for slot in case['slots']},
    ) == case['expected']


def test_unlogged_sets_and_untimed_activities_keep_their_planned_values():
    planned = {
        'duration_seconds': 1200, 'notes': 'planned note',
        'sets': [{'metrics': [_value(60)], 'notes': 'x'}, {'metrics': [_value(70)]}, {'metrics': [_value(80)]}],
    }
    logged = {'sets': [{'metrics': [_value(65)]}, {'metrics': [], 'tags': [{'id': 'top'}]}]}

    assert _capture(logged, planned) == {
        'schema': 1, 'duration_seconds': 1200,
        # The third set was removed in the session, so it is not planned again.
        'sets': [{'metrics': [_value(65)], 'notes': None}, {'metrics': [_value(70)], 'notes': None, 'tags': ['top']}],
    }


def test_sets_without_values_still_count():
    assert len(_capture({'sets': [{'metrics': []}, {'metrics': []}]})['sets']) == 2


def test_recorded_time_wins_and_impossible_time_is_left_out():
    assert _capture({'duration_seconds': 90, 'sets': []}, {'duration_seconds': 60})['duration_seconds'] == 90
    assert _capture({'duration_seconds': 200000, 'sets': []}) is None


def test_values_the_metric_no_longer_accepts_are_left_out():
    captured = capture_activity(
        {'metrics': [_value(500)], 'tags': [{'id': 'heavy'}]}, None, has_sets=False,
        columns={('weight', None): lambda value: value <= 100}, active_tags=ACTIVE_TAGS,
    )
    assert captured == {'schema': 1, 'tags': ['heavy']}


def test_a_rounds_unlogged_activity_keeps_its_planned_values_and_member_tags_are_captured():
    run = {
        'slots': [{'id': 'run-a', 'source_slot_id': 'a'}, {'id': 'run-b', 'source_slot_id': 'b'}],
        'rounds': [{'members': [
            {'circuit_run_slot_id': 'run-a', 'metrics': [_value(12)], 'tags': [{'id': 'top'}]},
            {'circuit_run_slot_id': 'run-b', 'metrics': []},
        ]}],
    }
    planned = {'duration_seconds': 600, 'rounds': [
        {'slots': [{'slot_id': 'a', 'metrics': [_value(10)]}, {'slot_id': 'b', 'metrics': [_value(20)]}]},
        {'slots': []},
    ]}
    columns = _columns({'metrics': ['weight'], 'splits': []})

    assert capture_circuit(run, planned, columns_by_slot={'a': columns, 'b': columns}, active_tags=ACTIVE_TAGS) == {
        'schema': 1, 'duration_seconds': 600, 'rounds': [{'notes': None, 'slots': [
            {'slot_id': 'a', 'metrics': [_value(12)], 'tags': ['top']},
            {'slot_id': 'b', 'metrics': [_value(20)]},
        ]}],
    }


def _item(activity_id, **fields):
    return {'type': 'activity', 'activity_definition_id': activity_id, **fields}


def test_replacing_sections_keeps_identity_and_optionally_planned_values():
    plan = {'schema': 1, 'duration_seconds': 60}
    existing = [
        {'id': 's1', 'name': 'Main', 'default_activity_group_id': 'g', 'duration_minutes': 10, 'items': [
            _item('a', item_key='a1', prescription=plan), _item('b', item_key='b1'), _item('a', item_key='a2'),
        ]},
        {'id': 's2', 'name': 'Dropped', 'items': []},
    ]
    session = {'sections': [
        {'name': 'Finisher', 'template_section_id': 'foreign', 'items': [_item('b')]},
        {'name': 'Main', 'template_section_id': 's1', 'items': [_item('a'), _item('c'), _item('a')]},
    ]}
    data = {'template_color': '#112233', 'sections': existing}

    result = replace_template_sections(data, existing, session, keep_plans=True)

    assert result['template_color'] == '#112233'
    finisher, main = result['sections']
    assert finisher == {'name': 'Finisher', 'items': [_item('b')]}
    assert (main['id'], main['default_activity_group_id'], main['duration_minutes']) == ('s1', 'g', 10)
    assert main['items'] == [_item('a', item_key='a1', prescription=plan), _item('c'), _item('a', item_key='a2')]

    without = replace_template_sections(data, existing, session, keep_plans=False)
    assert without['sections'][1]['items'][0] == _item('a', item_key='a1')


def test_replacing_sections_replaces_the_total_duration():
    data = {'total_duration_minutes': 60, 'sections': []}
    timed = {'sections': [{'name': 'Main', 'duration_minutes': 25, 'items': [_item('a')]}]}
    untimed = {'sections': [{'name': 'Main', 'items': [_item('a')]}]}
    assert replace_template_sections(data, [], timed, keep_plans=True)['total_duration_minutes'] == 25
    assert 'total_duration_minutes' not in replace_template_sections(data, [], untimed, keep_plans=True)
    assert data['total_duration_minutes'] == 60
