"""A field a request schema leaves out takes its documented default, never a server error.

``validate_request`` passes on only the fields a request set (``exclude_unset``), so a handler reading
an optional field must use its default rather than index it.
"""
import pytest

from scripts.browser_showcase_seed import SHOWCASE_ROOT_ID
from tests.conftest import session_headers_for
from tests.integration.test_cross_account_access import owner_records  # noqa: F401  (fixture)

ROUTES = [
    ('PUT', '{root}/activity-instances/{instance_id}/tags'),
    ('PUT', '{root}/activity-sets/{set_id}/tags'),
    ('POST', '{root}/activities/{activity_id}/goals'),
    ('POST', '{root}/activity-groups/{group_id}/goals'),
    ('PATCH', '{root}/circuit-runs/{run_id}/members/{member_id}/metrics'),
    ('PUT', '{root}/goals/{goal_id}/associations/batch'),
    ('PATCH', '{root}/goals/{goal_id}/pause'),
]


@pytest.mark.parametrize('method,path', ROUTES)
def test_an_empty_body_takes_the_schemas_defaults(client, db_session, owner_records, method, path):
    from models import User
    headers = session_headers_for(db_session.get(User, 'sweep-admin'))
    response = client.open(f'/api/{path.format(root=SHOWCASE_ROOT_ID, **owner_records)}', method=method, json={},
                           headers=headers)
    assert response.status_code < 500, response.get_data(as_text=True)[:300]


def test_pausing_with_an_empty_body_pauses(client, db_session, owner_records):
    from models import User
    headers = session_headers_for(db_session.get(User, 'sweep-admin'))
    response = client.patch(f'/api/{SHOWCASE_ROOT_ID}/goals/{owner_records["goal_id"]}/pause', json={}, headers=headers)
    assert response.status_code == 200, response.get_data(as_text=True)[:300]
    assert response.get_json().get('is_paused', response.get_json().get('paused')) is True
