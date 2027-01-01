#!/usr/bin/env python3
"""
Cloud Run job entrypoint for the nightly database backup.

Exits non-zero unless a verified dump reached the bucket, which is what the failure alert watches
(infra/alerts). Setup and restores: docs/architecture/BACKUP_RESTORE_RUNBOOK.md.
"""
import os
import sys

from google.cloud import storage
from sqlalchemy import create_engine
from sqlalchemy.orm import sessionmaker

PROJECT_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
if PROJECT_ROOT not in sys.path:
    sys.path.insert(0, PROJECT_ROOT)

from models import utc_now  # noqa: E402
from services.database_backup_service import back_up, record_backup_run  # noqa: E402


def main():
    # The session pooler: pg_dump can't use the transaction pooler.
    database_url = os.getenv("SUPABASE_SESSION_POOLER_URL")
    bucket_name = os.getenv("BACKUP_BUCKET")
    if not database_url or not bucket_name:
        print("SUPABASE_SESSION_POOLER_URL and BACKUP_BUCKET are required", file=sys.stderr)
        return 2

    backup = None
    try:
        backup = back_up(database_url, storage.Client().bucket(bucket_name), utc_now())
        print(f"Database backup stored: {backup['object']} ({backup['bytes']} bytes)", flush=True)
    except Exception as exc:
        print(f"Database backup failed: {exc}", file=sys.stderr)

    # Best effort: a backup that exists is a success even if the note about it isn't saved.
    engine = create_engine(database_url, pool_pre_ping=True)
    try:
        with sessionmaker(bind=engine)() as db_session:
            record_backup_run(db_session, backup=backup)
    except Exception as exc:
        print(f"Recording the backup run failed: {exc}", file=sys.stderr)
    finally:
        engine.dispose()
    return 0 if backup else 1


if __name__ == "__main__":
    sys.exit(main())
