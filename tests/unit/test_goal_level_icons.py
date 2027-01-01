"""The goal level icons the client offers must be exactly the ones the API accepts."""

import json
import re
from pathlib import Path

from validators.goals import GOAL_LEVEL_ICONS

ROOT = Path(__file__).resolve().parents[2]
CLIENT = ROOT / 'client' / 'src'
APPLE_CATALOG = ROOT / 'apple' / 'FractalKit' / 'Sources' / 'FractalDesign' / 'GoalIconCatalog.json'
WEB_CATALOG = CLIENT / 'utils' / 'goalIconCatalog.json'


def _values(path, list_name):
    source = path.read_text(encoding='utf8')
    body = re.search(rf'export const {list_name} = \[(.*?)\];', source, re.S).group(1)
    return set(re.findall(r"value: '([^']+)'", body))


def test_client_icon_shapes_match_the_api_icon_set():
    client_icons = (
        _values(CLIENT / 'utils' / 'goalCharacteristics.js', 'ICON_SHAPES')
        | _values(CLIENT / 'components' / 'atoms' / 'goalIcons' / 'illusionShapes.js', 'ILLUSION_SHAPE_OPTIONS')
    )
    assert client_icons == set(GOAL_LEVEL_ICONS)


def test_goal_icon_catalog_matches_api_and_apple_bundle():
    web_entries = json.loads(WEB_CATALOG.read_text(encoding='utf8'))
    apple_entries = json.loads(APPLE_CATALOG.read_text(encoding='utf8'))
    assert web_entries == apple_entries
    assert {item['value'] for item in web_entries} == set(GOAL_LEVEL_ICONS)
    for item in web_entries:
        assert item['label'].strip()
        assert item['quote'].strip()
