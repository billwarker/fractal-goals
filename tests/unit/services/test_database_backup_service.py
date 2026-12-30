import datetime
import subprocess
from pathlib import Path

import pytest

import services.database_backup_service as backups
from services.app_settings import DATABASE_BACKUP_STATE_KEY, get_app_setting

NOW = datetime.datetime(2027, 1, 5, 6, 45, tzinfo=datetime.timezone.utc)
URL = 'postgresql://user:sekret@db.example.test/postgres'


class FakeBucket:
    def __init__(self):
        self.stored = {}

    def blob(self, name):
        bucket = self

        class Blob:
            def upload_from_filename(self, path, *, if_generation_match, timeout):
                assert if_generation_match == 0
                bucket.stored[name] = Path(path).read_bytes()

        return Blob()


@pytest.fixture
def postgres_tools(monkeypatch):
    """Stands in for pg_dump and pg_restore; a test changes how they answer."""
    answers = {'pg_dump': (0, ''), 'pg_restore': (0, '1; TABLE public alembic_version postgres'), 'error': ''}

    def run(command, **_kwargs):
        code, output = answers[command[0]]
        for argument in command:
            if argument.startswith('--file='):
                Path(argument.removeprefix('--file=')).write_bytes(b'dump')
        return subprocess.CompletedProcess(command, code, stdout=output, stderr=answers['error'])

    monkeypatch.setattr(backups.subprocess, 'run', run)
    return answers


@pytest.mark.unit
def test_a_verified_dump_is_stored_under_the_time_it_was_made(postgres_tools):
    bucket = FakeBucket()

    assert backups.back_up(URL, bucket, NOW) == {'object': 'nightly/2027-01-05T064500Z.dump', 'bytes': 4}
    assert bucket.stored == {'nightly/2027-01-05T064500Z.dump': b'dump'}


@pytest.mark.unit
@pytest.mark.parametrize('tool, answer, message', [
    ('pg_dump', (1, ''), 'pg_dump failed: connection refused'),
    ('pg_restore', (1, ''), 'pg_restore failed: connection refused'),
    ('pg_restore', (0, 'TABLE public users'), 'alembic_version'),
])
def test_a_dump_that_cannot_be_trusted_is_never_stored(postgres_tools, tool, answer, message):
    postgres_tools[tool] = answer
    postgres_tools['error'] = 'connection refused'
    bucket = FakeBucket()

    with pytest.raises(backups.BackupError, match=message):
        backups.back_up(URL, bucket, NOW)
    assert bucket.stored == {}


@pytest.mark.unit
def test_a_timeout_does_not_print_the_database_password(monkeypatch):
    def run(command, **kwargs):
        raise subprocess.TimeoutExpired(command, kwargs['timeout'])

    monkeypatch.setattr(backups.subprocess, 'run', run)
    with pytest.raises(backups.BackupError) as caught:
        backups.back_up(URL, FakeBucket(), NOW)
    assert 'sekret' not in str(caught.value)


@pytest.mark.unit
def test_a_failed_run_keeps_the_last_good_backup_on_record(db_session):
    good = {'object': 'nightly/a.dump', 'bytes': 4}
    backups.record_backup_run(db_session, backup=good, now=NOW)
    backups.record_backup_run(db_session, backup=None, now=NOW + datetime.timedelta(days=1))

    state = get_app_setting(db_session, DATABASE_BACKUP_STATE_KEY)
    assert state['last_run_status'] == 'failed'
    assert state['last_run_at'].startswith('2027-01-06')
    assert state['last_success_at'].startswith('2027-01-05')
    assert state['last_backup'] == good
