# Make the repo fast and safe for AI agents

## Context

AI agents now do most of the work here. The app code is in good shape: clear layers, 2,487 backend tests, 524 frontend test files, gates that only tighten. What slows agents down is the material around it: a very long file they must read first, checks that fail late or for bookkeeping reasons, worktrees that can't run the tests, and old files that look current.

**Goal:** an agent starts with the right context in a few thousand tokens, finds its mistakes locally in minutes, and sees red CI only when something is really broken.

## Grades today

| Area | Grade | Evidence |
|---|---|---|
| Architecture and layering | A | Service-owned writes, shared rule fixtures, few oversized files |
| Test depth | A | Broad suites; coverage, type and size limits that only tighten |
| Agent onboarding | D | `index.md` is 77 KB (about 19k tokens) and was edited in 110 of the last 449 commits |
| Local feedback | C- | `./run-tests.sh doctor` fails in this worktree (no venv); most type and bookkeeping failures first appear in CI |
| iPhone CI | F | Last 42 Apple CI runs: 6 passed, 26 failed, 10 cancelled. Nightly parity: 0 passes in 6 runs |
| Backend CI speed | C | 21 of its 23 minutes is one serial pytest run |
| Repo hygiene | D+ | 108 mostly stale docs, 59 committed screenshot and coverage files, about 39 unused client files |
| Process rules | C | Rules are split across `CLAUDE.md`, `.agent/rules`, and private Claude memory that other agents can't see |
| **Overall** | **C+** | A strong product codebase inside a slow delivery loop |

## What costs the most time

1. **iPhone parity.** In the last 30 days, 127 of 167 commits touched `apple/`, 91 of them with no `client/src` change. Generated files and score ledgers were about 22% of all lines changed over 90 days.
2. **A red signal nobody can use.** The nightly hits its 90-minute limit during the first of three recipe passes. A timeout counts as "cancelled", so the `if: failure()` step never opens an issue. Several PR parity failures repeat the same differences (`auth.login`, `create-session#start`, `selection.new-fractal`) from run to run.
3. **Failures that could be caught locally.** The type check failed in 11 of the last 19 failed Backend CI runs. The maintainability audit failed 6 Frontend CI runs, and catalogue or generated-file checks failed 7 runs across Frontend and Apple CI.
4. **Reading cost.** `.agent/rules/index.md` tells agents to update `index.md` after every major task, so it keeps growing despite its own "keep this a map" rule.

## Plan

Work from a new branch off `main`, after `simplify_goal_creation_ux` lands (it has 115 changed files and is 7 commits behind). One PR per phase.

### Phase 1: One short set of agent rules

- Add `AGENTS.md` (under 150 lines, draft below) as the only rulebook. `CLAUDE.md` becomes `@AGENTS.md` plus anything Claude-specific; `.agent/rules/index.md` becomes a pointer to it.
- Cut `index.md` to 12 KB or less: product, layers, where things live, invariants, links. Move the domain sections, without losing content, to `docs/domains/{goals,sessions,programs,notes,analytics,media,sync,admin,landing-demo,iphone}.md`. Agents read only the one they need.
- Add nested `CLAUDE.md` files in `client/`, `services/`, `apple/` and `tests/` (30 lines each at most) for local rules.
- Move shared knowledge out of private memory into the repo: Playwright serves the built `dist`, port 8012 clashes, commit by path, never commit unasked, how deploys work.
- Add a CI size check: `index.md` 12 KB, `AGENTS.md` 150 lines.

### Phase 2: Remove the dead weight

| Remove | Size | Note |
|---|---|---|
| `client/_migration_screenshots/` | 23 files, 5.4 MB | Last changed in January; only one old planning doc mentions it |
| `client/coverage/` | 36 files, 0.9 MB | Generated and already gitignored |
| `docs/features`, `docs/migrations`, `docs/planning` | 108 files, 0.9 MB | Mostly January to March. First move anything still linked or true into `docs/domains/` |
| Unused client modules | about 39 files, 3,900 lines | Not reachable from `main.jsx`. 15 are still in the iPhone catalogue, so they create parity work for UI nobody sees |
| Exceptions in `maintainability-audit.mjs` | 14 missing files, 10 loose caps | For example, `Landing.jsx` is 196 lines with a cap of 1,061 |
| `.agent/artifacts/`, the Vite template `client/README.md`, tracked `.claude/settings.local.json` | small | Stale or personal |

- Examples of unused modules: `SelectActivitiesModal`, `SessionModal`, `Sidebar`, `SessionNotesPreview`, `ActivityGraphSelector`, `GoalChildrenList`, `useSessionTimer`. Remove their tests, mocks, gallery specimens and catalogue entries in the same change.
- **Your call:** `AnnotationLayer` and `AnnotationModal` are unused, but `index.md` mentions remaining annotation work. Default: keep them.
- Move finished plans to `planning/archive/`, with a one-line status index for active ones. Default agent searches skip the archive through `.ignore`.
- Add an unused-module check to CI so this doesn't build up again.

Git history keeps everything removed. I won't rewrite history: the whole `.git` folder is only 53 MB.

### Phase 3: Fast local feedback

- **`scripts/setup-worktree.sh`**: finds or creates the venv, installs client packages, checks Postgres and picks a free browser-test port. A Claude `SessionStart` hook runs its quick check. Fix `install-git-hooks.sh`, which refuses to run in a worktree.
- **`./run-tests.sh changed`**: compares with `origin/main` and runs only what applies, in parallel: type checks, lint, size audits, related Vitest files, matching pytest files, and catalogue checks. This is the required "done" check, and pre-push uses it.
- **`./run-tests.sh sync-generated`**: regenerates OpenAPI, Swift types, tokens, component specs, WebCSS and the catalogue, in order. Every "out of date" failure names this one command.
- Read the port in `client/playwright.config.js` from `BROWSER_SERVER_PORT`, so parallel sessions stop clashing.
- Mark generated files in `.gitattributes`, so reviews skip them.

### Phase 4: CI that means something

- **Backend:** run pytest in parallel with `pytest-xdist`, one database per worker (extend `scripts/run_isolated_backend_tests.py`). Keep `tests/performance` serial, and keep every test and the 80% coverage floor. Target: under 10 minutes, to be confirmed by measurement.
- **Nightly parity:** split the gallery and each recipe pass into separate jobs, and shard the recipes. A final job reports anything that isn't a success, timeouts included, in one reused issue.
- **PR parity.** Your three-platform rule stays. What changes is which checks block a merge:
  - Blocking: Swift build and tests, the app's UI journeys, catalogue, API coverage, and the `parity-pending.json` acknowledgement.
  - Advisory on PRs: pixel, position and paint comparisons. The nightly enforces them, and a regression there must be fixed before the next iPhone release.
- Fix or formally accept the parity differences that keep repeating, then require 10 green Apple CI runs in a row before making pixel checks blocking again.
- Quarantine flaky UI tests with an owner and an expiry date, instead of only retrying them.

### Phase 5: Less code per feature

- **Route boilerplate:** 185 `except SQLAlchemyError` blocks repeat the same session, rollback, log and close code. Add one `@db_route` decorator in the shared API helpers, convert one blueprint per PR starting with `activities_api.py`, and lower the cap each time.
- **Parity ledgers:** merge the literal, reuse, backlog and score files where one can replace another. Retire any check that hasn't caught a real defect in 60 days.
- **Ported rules:** keep the shared fixtures. Before porting another rule to Swift, prefer having the server return the computed value, unless it's needed offline.
- **Skills** in `.claude/skills/`: `new-endpoint`, `new-web-surface`, `iphone-parity` (the process half of the 33 KB `PARITY.md`) and `release`. They load only when used.

## How agents should work from now on

1. **Match process to size.** Small fix: no plan, one regression test. Feature: a one-page plan with your grading. Cross-cutting change: a full plan. *(This narrows your current "all plans" rule, so edit it if you disagree.)*
2. **One worktree, branch and concern per agent.** Aim for PRs under about 800 hand-written lines; ship web and iPhone as stacked PRs when larger.
3. **Done means:** `run-tests.sh changed` passes, the change was seen working, replaced code is deleted, and the summary lists what wasn't checked.
4. **Docs change only when a rule or owner changes.** Never append feature history to `index.md`.
5. **Every new gate needs** a local command, a one-line fix message, and a removal condition.
6. **Fresh-context review** (`/code-review`) for auth, sync, migrations and tenant isolation.
7. **Monthly cleanup:** unused modules, stale exceptions, flaky tests, finished plans.

## Draft `AGENTS.md`

```md
# Working in Fractal Goals
Flask + PostgreSQL API, React web client, SwiftUI iPhone app, Tauri Mac shell.

## Start
- Run `scripts/setup-worktree.sh` in a new worktree.
- Read `index.md`, then only the `docs/domains/` page for your area.
- Don't use `planning/archive/` as a guide to current behaviour.

## Rules
- Backend: blueprint -> validator -> service -> serializer. Services own writes and events.
- Every query filters by owner and excludes soft-deleted rows.
- Web server data lives in TanStack Query; in-session writes go through the outbox.
- Features ship on web desktop, web mobile and iPhone, or are listed in `apple/parity-pending.json`.
- Never hand-edit generated files; run `./run-tests.sh sync-generated`.
- Delete what you replace.

## Check
- While working: `./run-tests.sh file <path>`
- Before finishing: `./run-tests.sh changed`
- Browser tests use `client/dist`: run `npm run build` first.

## Git
- Leave changes uncommitted until asked. Commit by explicit path; other sessions may share the checkout.
- Never stop a server you didn't start; use another port.

## Plans
- Features: use planning mode, grade the current code F to S, aim for S+, cover all three platforms.
- Save approved plans in `planning/`; archive them when shipped.
```

## Order and payoff

| Order | Work | Why then |
|---|---|---|
| 1 | Phase 1, plus nightly reporting from Phase 4 | Helps every later session; low risk |
| 2 | Phase 3 | Moves the most common failures out of CI |
| 3 | Phase 2 | Safer once `changed` can check the deletions |
| 4 | Rest of Phase 4 | Biggest cut in waiting time |
| 5 | Phase 5 | Gradual, alongside features |

## What S+ looks like

| Measure | Now | Target |
|---|---|---|
| Required startup reading | about 19k tokens | under 5k |
| New worktree ready to test | fails | one command |
| Apple CI pass rate | 6 of 42 | over 90% |
| Nightly parity | 0 of 6 | green, or an issue within a day |
| Backend CI | 20 min median | under 10 min |
| CI failures from types, size limits or generated files | 24 in the runs sampled | near zero |

## Verification

- **Phase 1:** start a new session with a small task in each area; confirm it finds the right files using `index.md` and one domain page. Check that every link resolves and every removed `index.md` section has a new home.
- **Phase 2:** full backend, frontend, browser and `swift test` runs, a client build, the visual sweep, and all catalogue checks.
- **Phase 3:** create a new worktree, run setup, then `changed`. Add a type error, an oversized file and a stale catalogue on purpose; each must fail locally with its fix command.
- **Phase 4:** compare test counts and coverage before and after going parallel; repeat 5 times to expose order dependence. Force a nightly timeout and confirm an issue opens.
- **Phase 5:** existing integration tests pass unchanged for each converted blueprint.

## Limits of this audit

- CI figures cover up to the last 100 runs per workflow (42 for Apple, 6 for the nightly). A failed run can fail in several places.
- Unused modules come from an import trace, cross-checked by text search. Each needs a final check before deletion.
- I didn't run the test suites or profile slow tests, so the backend time target is an estimate.
- Files were read on this branch; `main` is 7 commits ahead. I checked its agent rules, PR template and parity gate, and this plan builds on them.

After approval, save this as `planning/agent-development-optimization-2026-12.md`.
