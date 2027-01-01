"""The nightly database backup: the only one there is, since Supabase's Free plan makes none."""
import datetime
import subprocess
import tempfile
from pathlib import Path

from services.app_settings import DATABASE_BACKUP_STATE_KEY, record_job_run

DUMP_TIMEOUT_SECONDS = 900
UPLOAD_TIMEOUT_SECONDS = 300
# Any dump of this app holds it, and a restore can't be matched to the code without it.
REQUIRED_TABLE = "TABLE public alembic_version"


class BackupError(RuntimeError):
    pass


def _run(command: list[str]) -> str:
    try:
        done = subprocess.run(command, capture_output=True, text=True, timeout=DUMP_TIMEOUT_SECONDS)
    except subprocess.TimeoutExpired:
        # Not chained: the exception carries the command, and so the database password.
        raise BackupError(f"{command[0]} took longer than {DUMP_TIMEOUT_SECONDS} seconds") from None
    if done.returncode:
        raise BackupError(f"{command[0]} failed: {done.stderr.strip()[:500]}")
    return done.stdout


def dump_database(database_url: str, path: Path) -> int:
    """Dump to path and prove the archive can be read. Returns its size in bytes."""
    _run(["pg_dump", "--format=custom", "--no-owner", "--no-privileges", f"--file={path}", database_url])
    if REQUIRED_TABLE not in _run(["pg_restore", "--list", str(path)]):
        raise BackupError("The dump doesn't contain alembic_version")
    return path.stat().st_size


def back_up(database_url: str, bucket, now: datetime.datetime) -> dict:
    """Store one verified dump in the bucket, whose lifecycle rule deletes it after 30 days."""
    name = f"nightly/{now:%Y-%m-%dT%H%M%SZ}.dump"
    with tempfile.TemporaryDirectory(prefix="fractal-backup-") as directory:
        path = Path(directory) / "database.dump"
        size = dump_database(database_url, path)
        # Generation 0 means "only if new": the job may add backups, never replace one.
        bucket.blob(name).upload_from_filename(
            str(path), if_generation_match=0, timeout=UPLOAD_TIMEOUT_SECONDS,
        )
    return {"object": name, "bytes": size}


def record_backup_run(db_session, *, backup: dict | None, now=None) -> dict:
    """Note the run for Admin → Overview → System. Pass the backup made, or None for a failure."""
    state = record_job_run(
        db_session, DATABASE_BACKUP_STATE_KEY, succeeded=backup is not None, now=now,
        last_backup=backup,
    )
    db_session.commit()
    return state
