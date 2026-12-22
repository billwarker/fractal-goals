# Working in Fractal Goals

The one rulebook for every coding agent. Flask + PostgreSQL API, React web client, SwiftUI iPhone app,
Tauri Mac shell.

## Start

1. Read [index.md](index.md), then only the `docs/domains/` page for the area you're changing.
2. Read the local rules for the folders you touch: [client](client/CLAUDE.md), [services](services/CLAUDE.md),
   [apple](apple/CLAUDE.md), [tests](tests/CLAUDE.md).
3. Treat `planning/` as history. The code and `docs/domains/` describe current behaviour.
4. In a new worktree, `./run-tests.sh doctor` says what's missing. The backend commands need a
   `fractal-goals-venv` at the worktree's root.

## Rules

- Backend: blueprint → validator → service → serializer. Services own writes, transactions and events.
- Every query filters by owner and excludes soft-deleted rows.
- Web server data lives in TanStack Query; in-session writes go through the outbox (`client/src/offline/`).
- Every new feature ships on web desktop, web mobile and the native iPhone app together. The iPhone may lag only
  with an entry and a reason in `apple/parity-pending.json`; `pending` entries expire after 14 days.
- Generated files are regenerated, never hand-edited (see the local rules for the command).
- Delete what you replace: old code, its tests, styles and exceptions.
- A new quality gate needs a local command, a one-line fix message and a condition for removing it.

## Check your work

- While working: `./run-tests.sh file <path>` (backend); `npm run test:related -- <files>` in `client/`.
- Before finishing: `./run-tests.sh lint`, the tests for what you changed, and for web or API changes
  `node apple/scripts/check-components.mjs --since origin/main` and `node apple/scripts/check-api-coverage.mjs`.
- See the change working in the app, not only in tests.
- In your summary, say what you didn't check.
- Get a fresh-context review for changes to auth, sync, migrations or tenant isolation.

## Git and shared machines

- Leave changes uncommitted until asked: the owner reviews first.
- Commit by explicit path (`git commit -m … -- <files>`). Other sessions may have work in the same checkout.
- One worktree, branch and concern per agent. Aim for under about 800 hand-written lines per PR.
- Never stop a server or process you didn't start. Port 8012 is often in use; see [tests](tests/CLAUDE.md).
- Releasing is merging a PR into `main` on GitHub. Cloud Build then waits for every GitHub check on that commit,
  migrates and deploys, so a red check stops the release.

## Plans

- Small fix: no plan; start with a failing regression test.
- Feature or cross-cutting change: present the plan in planning mode so it can be edited inline. Grade the
  existing codebase for that area from F to S, then propose what would reach S+ in engineering quality,
  usability and overall quality. Include a section each for web desktop, web mobile and iPhone.
- Save a confirmed plan as markdown in `planning/`.

## Documentation

- Update a domain page when a rule or owner changes. Replace text; don't append history.
- Keep `index.md` under 12 KB and this file under 150 lines (`python scripts/check_agent_docs.py`).
