# Backup & Restore Runbook

Operational runbook for protecting and recovering the Fractal Goals production
database. Beta invites must not go out until the Verification Log at the bottom
has at least one completed row.

## 1. Scope and Data Inventory

| Item | Value |
| --- | --- |
| Production database | Supabase Postgres (project `fractal-goals`) |
| Runtime connection | `SUPABASE_DATABASE_URL` (pooled, Secret Manager, `sslmode=require`) |
| Migration connection | `SUPABASE_DIRECT_DATABASE_URL` (direct, Secret Manager) |
| What lives in it | All user data: accounts, goals, sessions, activities, programs, notes, analytics profiles, email delivery events, product telemetry |
| What does NOT live in it | Built frontend assets, Secret Manager secrets, the landing static snapshot (regenerable via publish) |

Everything that matters is in the one Postgres database. Recovering the
database recovers the product.

## 2. Backup Posture

The production project is on Supabase's Free plan, which makes **no backups**. Ours are the only ones, all in the
private bucket `gs://fractal-goals-premigration-backups`, which deletes objects after 30 days:

| Backup | When | Where |
| --- | --- | --- |
| Nightly | 06:45 UTC, by the `backup-database` Cloud Run job (`scripts/run_database_backup.py`) | `nightly/<UTC time>.dump` |
| Pre-migration | Every deploy, before migrations (§5) | `premigration/<build id>.dump` |

Both are `pg_dump --format=custom` archives, checked with `pg_restore --list` before they count. A failed nightly run
raises the **Database backup failed** alert (`infra/alerts/`). Admin → Overview → System warns after 48 hours without
a success, which also catches a trigger that never fires.

### RPO / RTO targets

- **RPO (max acceptable data loss): 24 hours**, the gap between nightly backups.
- **RTO (max acceptable downtime): 2 hours**: `pg_restore` into a fresh project, plus redeploying with updated secrets.
- Move to Supabase Pro, which adds its own daily backups, at 6 paying subscribers or a 300 MB database, whichever
  comes first ([billing plan](../../planning/stripe-billing-2026-12.md)).

### One-time setup of the nightly job

The deploy creates and updates the job; the rest is set up once, by hand. The runtime account may only add objects, so a
compromised backend can't read or delete a backup.

```bash
PROJECT_ID=fractal-goals

gcloud storage buckets add-iam-policy-binding gs://$PROJECT_ID-premigration-backups \
  --member="serviceAccount:fractal-runtime@$PROJECT_ID.iam.gserviceaccount.com" --role="roles/storage.objectCreator"

# After the first deploy that includes the job:
gcloud run jobs execute backup-database --region=us-east1 --wait
gcloud storage ls -l "gs://$PROJECT_ID-premigration-backups/nightly/"

gcloud run jobs add-iam-policy-binding backup-database --region=us-east1 \
  --member="serviceAccount:cloud-jobs-scheduler@$PROJECT_ID.iam.gserviceaccount.com" --role="roles/run.invoker"

gcloud scheduler jobs create http backup-database-nightly \
  --location=us-east1 --schedule="45 6 * * *" --time-zone="Etc/UTC" \
  --uri="https://run.googleapis.com/v2/projects/$PROJECT_ID/locations/us-east1/jobs/backup-database:run" \
  --http-method=POST --oauth-service-account-email="cloud-jobs-scheduler@$PROJECT_ID.iam.gserviceaccount.com" \
  --oauth-token-scope="https://www.googleapis.com/auth/cloud-platform" \
  --attempt-deadline=180s --max-retry-attempts=3 --min-backoff=300s --max-backoff=1800s
```

Then create the alerts ([infra/alerts](../../infra/alerts/README.md)).

## 3. Verify-Backups Procedure (monthly + before each invite wave)

1. `gcloud storage ls -l "gs://fractal-goals-premigration-backups/nightly/"`: the newest dump is under 24 hours old, and
   about as large as the ones before it.
2. Admin → Overview → System shows a recent success for **Database backup (nightly)**.
3. Add a row to the Verification Log below.

## 4. Restore Procedures

**After any production restore (4a or 4b), before reopening traffic, run
`python scripts/reset_sync_epoch.py` against the restored database.** Device sync positions are
transaction ids, which a restore rewinds; the reset makes every device start from a snapshot.

### 4a. Bad data or a bad migration

There is no point-in-time restore. Prefer repairing the damaged rows from a dump restored on the side (4c): restoring
over the whole database loses everything since that dump. If it must be replaced, use 4b, so the damaged database
survives until the new one is proven.

### 4b. Restore into a fresh project (project loss / provider failure)

1. Announce downtime and stop writes: `gcloud run services update fractal-backend --region us-east1 --max-instances=0`.
   If Cloud Run refuses 0, pause the old Supabase project instead.
2. Create a new Supabase project (Postgres 17).
3. Download the newest dump from the bucket (§2): `gcloud storage cp gs://fractal-goals-premigration-backups/nightly/<name>.dump backup.dump`.
4. `psql "$NEW_DIRECT_DATABASE_URL" -c 'CREATE EXTENSION IF NOT EXISTS btree_gist SCHEMA extensions'`: Supabase keeps
   extensions outside `public`, and constraints fail without this one. Then
   `pg_restore --no-owner --no-privileges --schema=public -d "$NEW_DIRECT_DATABASE_URL" backup.dump`
   then `psql "$NEW_DIRECT_DATABASE_URL" -c 'ANALYZE;'`. A logical restore carries no
   planner statistics; until they exist, goal analytics on a long history can run
   quadratically (about 50 s for 10,000 sessions, measured October 29, 2026).
5. Check `alembic_version` against the deployed code (`python db_migrate.py heads`). If the dump is older, run the
   `migrate-db` job after the next step.
6. Update Secret Manager: `SUPABASE_DATABASE_URL`, `SUPABASE_DIRECT_DATABASE_URL` and
   `SUPABASE_SESSION_POOLER_URL` with the new project's connection strings.
7. Redeploy the backend with `--max-instances=1` so it picks up the new secrets; verify
   `/api/readyz` and log in with a test account.

### 4c. Restore drill (no production risk)

Prove that a nightly dump restores, in a throwaway Postgres 17 on your machine. The dump holds everyone's data: keep it
out of synced folders and delete it at the end.

```bash
gcloud storage cp gs://fractal-goals-premigration-backups/nightly/<name>.dump /tmp/drill.dump
docker run -d --rm --name restore-drill -e POSTGRES_PASSWORD=drill postgres:17
docker cp /tmp/drill.dump restore-drill:/tmp/drill.dump
docker exec restore-drill psql -U postgres -c "CREATE SCHEMA extensions" -c "CREATE EXTENSION btree_gist SCHEMA extensions"
docker exec restore-drill pg_restore -U postgres --no-owner --no-privileges --schema=public -d postgres /tmp/drill.dump
docker exec restore-drill psql -U postgres -c "ANALYZE" -c "SELECT version_num FROM alembic_version" \
  -c "SELECT count(*) FROM users" -c "SELECT count(*) FROM goals"
docker rm -f restore-drill; rm /tmp/drill.dump
```

Compare the counts with production, then log the drill. Run it quarterly, and once before the first charge.
`./run-tests.sh restore-drill` proves the same cycle on local test data only.

## 5. Pre-Migration Snapshot and Release Gates (automated in `cloudbuild.yaml`)

Every Cloud Build deploy now runs these gates, in order, and stops on the first failure:

1. **Require Passing CI.** `scripts/deploy_gates.py require-ci` confirms the commit's
   `migration-health`, `coverage`, `production-image`, `frontend` and `browser` checks
   all succeeded, so only tested commits are built and deployed. The build starts on the
   same push as CI, so checks still running are polled every 30 s for up to 40 min; a
   failed check stops it at once.
2. **Pre-Migration Backup.** A `postgres:17` step runs `pg_dump --format=custom`, proves it
   restorable with `pg_restore --list` (including `alembic_version`), and stores it at
   `gs://$PROJECT_ID-premigration-backups/premigration/$BUILD_ID.dump` *before*
   `migrate-db` runs.
3. **Candidate rollout.** Backend and frontend deploy with `--no-traffic --tag candidate`.
   `smoke-backend` checks `/api/readyz`, `/api/healthz` and an anonymous `/api/auth/me`
   (must be 401); `smoke-frontend` checks the shell, its strict `script-src`, the boot
   script, and the API proxy. Only then does `update-traffic --to-latest` promote the
   candidate. A failed smoke leaves traffic on the previous revision. The analytics-export
   and data-retention jobs update only after the backend is promoted.

Migrations stay expand/contract (see the migration policy): the previous revision keeps
serving against the migrated schema until promotion.

### One-time setup (required before the next deploy)

- Secret `GITHUB_CHECKS_TOKEN`: a fine-grained GitHub token whose repository access
  includes `billwarker/fractal-goals` (the repo is private, so a token without it gets
  404), with read-only **Actions** (the gate reads the commit's workflow jobs; fine-grained
  tokens cannot be granted Checks). Fine-grained tokens expire: a 401 at **Require
  Passing CI** means it needs rotating (`gcloud secrets versions add GITHUB_CHECKS_TOKEN
  --data-file=-`).
- Bucket `gs://<project-id>-premigration-backups`, private, with an object lifecycle
  rule matching the published retention window (for example, delete after 30 days).
- Cloud Build service account: Secret Manager Secret Accessor (both secrets), Storage
  Object Creator (backup bucket), Cloud Run Admin and Service Account User (already
  needed for deploys).
- Secret `SUPABASE_SESSION_POOLER_URL`: the Supabase **session** pooler URL (port 5432,
  user `postgres.<project-ref>`), used by the pre-migration backup. Cloud Build has no
  IPv6 route and the direct host is IPv6-only. The transaction pooler (6543) does not
  support `pg_dump`.

### Proving the gates (do once in a staging trigger)

1. Push a commit whose CI is red: the build must wait at **Require Passing CI** until
   the failure is reported, then stop with no image pushed.
2. Temporarily point `smoke-backend` at a path that returns 404: the build must stop at
   **Smoke Backend Candidate** and `gcloud run services describe fractal-backend` must
   still show 100% traffic on the previous revision.
3. Record both results in the Verification Log below.

### Emergency override

`gcloud builds submit --substitutions=_ALLOW_UNVERIFIED_DEPLOY=true` skips only the CI
gate; the build log records the override with the commit and build ID. Backup and smoke
gates cannot be skipped. Record every override in the Verification Log.

### Manual snapshot (outside Cloud Build)

For migrations run by hand, keep the previous practice:
`pg_dump --format=custom "$SUPABASE_DIRECT_DATABASE_URL" -f premigration-$(date +%Y%m%d%H%M).dump`,
then `pg_restore --list` it before migrating.

## 6. Verification Log

| Date | Operator | Backups verified | Drill performed | Result / notes |
| --- | --- | --- | --- | --- |
| 2026-09-09 | Automated local quality run | N/A — isolated test source | Logical dump/restore | Passed in 1.91s through `./run-tests.sh restore-drill`; table count and Alembic revision matched; disposable restored database removed. |
| _fill in during preflight_ | | | | |
