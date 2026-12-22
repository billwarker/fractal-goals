# Backend rules (services, blueprints, validators, models)

- Services own business rules, tenant checks, transactions and events. Blueprints only translate HTTP.
- Filter every query by owner and exclude soft-deleted rows. Bound dates, page sizes and query counts.
- Emit domain events after commit, or through the pending-event queue.
- Catch the exception you expect. Don't copy the rollback/log/500 block into new routes; the count is capped.
- A new serializer field goes into `contracts/entities.py` in the same change; then run
  `ENV=testing python scripts/generate_openapi.py`.
- A new table that reaches a fractal must be classified for sync (`models/sync.py`) and for demo snapshots
  (`services/demo_snapshot_service.py`). Integration tests fail until it is.
- Migrations are append-only; follow `docs/architecture/MIGRATION_POLICY.md`.
- Type errors fail CI even when tests pass: run `./run-tests.sh typecheck`.
