# Testing and quality gates

What each suite and gate covers, and how to run it quickly.

Use `./run-tests.sh` as the canonical entry point:

- `./run-tests.sh changed` — what this branch's changes can affect, in parallel; also the pre-push hook
- `./run-tests.sh sync-generated` — every generated file
- `./run-tests.sh backend` / `frontend` / `all`
- `./run-tests.sh coverage`
- `./run-tests.sh browser` / `restore-drill`
- `./run-tests.sh lint` (includes type checks and both maintainability gates)
- `./run-tests.sh typecheck`
- `./run-tests.sh maintain`
- `./run-tests.sh audit`
- `./run-tests.sh file <path>`

## CI gates

Backend CI gates migration health, one complete unit/integration/performance/e2e
coverage run, a production dependency audit, a logical backup/restore drill, and both
the backend and isolated MCP adapter production containers. Consolidating the test
layers avoids executing the same backend tests again only to collect coverage.
`pytest.ini` owns the services/blueprints coverage scope and ratcheted threshold;
`scripts/check_backend_coverage_gate.py` prevents CI from stripping it through `addopts`.
`scripts/check_backend_maintainability.py` caps oversized backend modules and exception debt.
`npm run check:unused` fails on client files that `main.jsx` can't reach.
Static types ratchet: basedpyright checks all backend application code against
`.basedpyright/baseline.json` (new errors fail; fixed ones drop out), and TypeScript `checkJs`
covers the client API layer, query keys, and pure view models with zero errors.
Frontend CI gates its production dependency audit, zero-warning lint, all-source
coverage, production build, responsive source checks, maintainability budgets, and
desktop/mobile Chromium workflows against the real Flask app and a disposable
PostgreSQL database. It also builds the nginx container and verifies security headers on the
app shell, deep links, service-worker files and error responses through
`scripts/check_frontend_headers.py`; shared nginx header includes preserve location-level
cache policies without losing CSP or the other headers.

The current backlog assessment and item-level evidence live in
[Backlog Quality Audit — September 2026](../../planning/backlog-quality-audit-2026-09.md).
The broader production assessment, release-gate gaps, and test-speed evidence are in
[Production Quality Audit — September 7, 2026](../../planning/production-quality-audit-2026-09-07.md).
The current code-quality and security assessment, its remediation, and the rerun evidence are in
[Code Quality and Security Audit — October 28, 2026](../../planning/code-quality-security-audit-2026-10-28.md).
The independent assessment of those changes and its round 2 remediation are in
[Remediation Review — October 29, 2026](../../planning/remediation-independent-review-2026-10-29.md).
Cloud Build deploys pass a CI gate, a verified pre-migration dump, and candidate smoke checks
before promotion (`scripts/deploy_gates.py`, runbook §5). Program browser specs also run in a
`desktop-late` project whose local date trails UTC, sharing `client/e2e/support/`.
The nginx shell CSP forbids inline script (boot logic lives in `client/public/boot/shell.js`);
`client/scripts/check-csp-enforcement.mjs` proves it in a real browser against the built container.
Read-path query and payload budgets for a power-user-sized account live in
`tests/performance/test_power_account_budgets.py`; the performance pass that introduced them is in
[Performance Pass — September 2026](../../planning/performance-pass-2026-09.md).
History scaling guards live in `tests/performance/test_history_scaling.py`; authenticated
static dependency budgets live in `client/scripts/bundle-budgets.mjs`; large-list/tree browser
checks live in `client/e2e/performance.spec.js`. The measured baseline and remediation evidence
are in [Performance Audit — October 12, 2026](../../planning/performance-audit-2026-10-12.md).

## Visual sweep

`npm run sweep` (in `client/`) is the visual review loop: every surface in `client/e2e/sweep/manifest.js`
(routes, plus modals opened by a step) is captured at 360/390/768/1440px in light and dark against the
read-only showcase fractal and admin user (`scripts/browser_showcase_seed.py`), with horizontal
overflow, touch-target (24px minimum, 40px recommended) and axe findings per capture. It writes the
`client/sweep-results/index.html` contact sheet; `SWEEP_ENFORCE=1` turns the findings into failures.
`npm run sweep:quick` covers phone and desktop in both themes (about half the captures) for fast local
checks. `.github/workflows/visual-sweep.yml` enforces it beside Frontend CI: the quick set on pull
requests that touch the client, every viewport nightly and on demand; captures retry once.
Add a manifest entry for every new page, modal or sheet.

## Test speed and helpers

Test speed: logic-only Vitest files start with `// @vitest-environment node` (no jsdom; `src/test/setup.js`
loads the DOM helpers only where a window exists), so new pure-logic tests should too. The browser
workflow suite signs `browser_user` in once (`e2e/auth.setup.js` → `e2e/.auth/`, read with
`apiToken()` from `e2e/support/session.js`); specs start signed in, and one that tests the sign-in
itself opts out with an empty `storageState`. `scripts/browser_test_server.py` serves through
Gunicorn (`BROWSER_SERVER_WORKERS`, default 3), forking only after releasing its database connections
and tearing down only in the owning process. `npm run test:browser:smoke` runs one journey per area on
desktop for quick local checks; CI runs the full suite. `npm run smoke` in `desktop/` drives the built Mac app
itself (sign-in, restart, menu-bar timer, offline edit kept across a quit) against the same test server.
`FRACTAL_TEST_SERVER=http://127.0.0.1:8012 swift test` in `apple/FractalKit` runs the iPhone engine's live suite
(shared merge cases, two devices offline, seeded lost answers) against it too.

Shared frontend test doubles live in `client/src/test/` (excluded from coverage), e.g.
`test/programs/` for the FullCalendar mock and Days fixtures; test files register them with
`vi.mock(path, () => import(helper))`.

`run-tests.sh` runs backend pytest through `scripts/run_isolated_backend_tests.py`, which
creates and drops a uniquely named disposable testing database. `FRACTAL_TEST_DATABASE_URL`
keeps that isolation through repeated test-environment bootstraps.
Backend tests build the schema once per pytest session and clear ORM rows in dependency
order between tests, preserving real commit and independent-connection semantics. Frontend tests use
four isolated Vitest threads. The `all` command runs the complete backend and frontend
suites concurrently and reports each result, reducing wall time without removing tests.
The delegated MCP adapter has a separate offline-capable unit suite at
`agent_adapter/tests/`, run with `./run-tests.sh agent-adapter` and in CI against the
pinned MCP SDK. Its runtime dependencies remain isolated from the Flask application.
See `tests/README.md` for full-suite execution details.

## Standing policy

Standing review rules—including boundary-case tests, broad-exception criteria, large-file
ownership seams, commit hygiene, and high-churn manual QA—live in
[Engineering Quality Policy](../architecture/ENGINEERING_QUALITY_POLICY.md).
