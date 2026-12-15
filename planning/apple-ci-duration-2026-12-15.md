# Part A: Apple CI, from an hour per push to about 20 minutes

## Context

On PR #28, every push waits about an hour for Apple CI. A flaky failure costs another hour to rerun. The
other workflows finish in about 10–15 minutes. Measured from run 49646904428 (`0a47ea5e`):

| Where the time goes | Time | Why |
|---|---|---|
| Waiting for an `xcode-27` macOS runner | 5–10 min, sometimes "not acquired" | Scarce runners; superseded pushes keep their jobs, and Desktop CI competes for the same pool |
| `parity-affected` → "Run affected parity checks" | **34m51s** | `--since origin/main`: the branch differs from main in 935 files, including tokens, so **every** push captures all 122 recipes on web and iPhone |
| Both jobs → "Generate the Xcode project" | 4m08s / 4m15s | Builds xcodegen from source each time. `actions/cache` only saves on a green job, and these jobs keep failing, so the cache stays empty |
| `iphone-app` → build of the app | ~16 min | Cold `xcodebuild` with no cached DerivedData (the same save-on-success problem) |
| `iphone-app` → UI tests | ~8 min | Fine, but a flake fails the job and the only remedy is a full rerun |

`parity-nightly.yml` already runs the full sweep, so PRs don't need to recapture everything on every push.

## Grade of the current state: **D**

| Area | Grade | Why |
|---|---|---|
| Scope of parity checks | D | "Affected" means affected since main, which on a long branch is everything |
| Caching | F | The caches exist but never save, because the jobs they would speed up are failing |
| Runner use | D | No `concurrency`, so stale pushes hold scarce macOS runners |
| Flake handling | D | One flaky UI test costs a ~45-minute rerun |
| Failure feedback | C | Timeouts of 45–60 min let a hung job burn the full allowance |

## Plan for an S+ result

### 1. Check parity against what changed since the last green run (the biggest win)
- In `parity-affected`, compute the base as the newer of two commits, then pass `--since <base>` to
  `npm run parity:affected` (`client/scripts/parity-affected.mjs` already takes `--since`):
  - the head SHA of the last run on this branch whose **`parity-affected` job** passed (job level, via
    `gh run list` + `gh run view --json jobs`);
  - the last commit that changed `apple/surface-scores.json`. The baseline was recorded from that code,
    so surfaces whose sources haven't changed since are already covered.

  If neither exists, fall back to `origin/main`. On this branch the job has never passed (every run back
  to `6ed89667` failed or was cancelled), so the baseline commit is what keeps the scope small today.
- Fetch enough history for that SHA (the existing `fetch-depth: 200`, then `git cat-file -e` to check the
  SHA, falling back to main when it's missing).
- Use the same base for the "Check if UI sources changed" filter, so a push touching only tests or
  backend skips the whole job (~1 min).
- Safety net: the nightly full sweep (`parity-nightly.yml`) and the full `--since origin/main` run on
  `push` to main (unchanged) still catch anything that slips through between green runs.
- Expected: a typical push captures 0–15 recipes, about 2–6 min instead of 35.

### 2. Caches that save even when a job fails
- Replace `actions/cache@v4` in `iphone-app` and `parity-affected` with `actions/cache/restore@v4`, plus
  `actions/cache/save@v4` under `if: always()`. Do the same in `fractalkit` for consistency.
- **xcodegen:** cache `apple/Tools/.build` keyed on `apple/Tools/Package.resolved` plus the Xcode version.
  On a hit, `swift build` is a no-op (~10 s instead of 4 min).
- **DerivedData:** cache `apple/.build/gallery/derived` (excluding `Logs/` and the test result bundles)
  with key `derived-xcode27.2-<Package.resolved + project.yml hash>-<sha>`, and restore by prefix. This
  gives warm SourcePackages, a warm module cache and reusable package builds. Measure the build step
  before and after, and keep the cache only if it saves at least 4 min (checkout mtimes may limit
  incremental reuse of the app target itself).

### 3. Stop stale pushes from holding runners
- Add to `apple-ci.yml`, `desktop-ci.yml`, `frontend-ci.yml`, `backend-ci.yml` and `visual-sweep.yml`:
  ```yaml
  concurrency:
    group: ${{ github.workflow }}-${{ github.ref }}
    cancel-in-progress: ${{ github.event_name == 'pull_request' }}
  ```
  On main, runs are never cancelled.

### 4. A flaky UI test reruns itself, not the whole job
- `xcodebuild test … -retry-tests-on-failure -test-iterations 2` in `iphone-app`. A test that fails
  then passes is reported as flaky in the log, and in the step summary via a grep, rather than hidden.
- This costs about 2 min per flake instead of a 45-minute rerun.

### 5. Timeouts that match the new durations
- `parity-affected` 60 → 30 min, `iphone-app` 45 → 30 min. A hang then fails within half an hour, and a
  real full-scope parity run (tokens changed since the last green run) still fits, since the full sweep
  measured 35 min with the old cold build. If one doesn't fit, label it for the nightly job.

### Expected result
| | Now | After |
|---|---|---|
| `parity-affected` | ~42 min | ~8–12 min (setup 5, captures 2–6) |
| `iphone-app` | ~42 min | ~20–25 min |
| Wall clock per push (incl. queue) | ~60–70 min | ~25–30 min |
| Cost of one flaky UI test | +45 min | +2 min |

## Critical files
- `.github/workflows/apple-ci.yml`: base SHA, cache restore/save, retry flags, timeouts, concurrency
- `.github/workflows/{desktop,frontend,backend}-ci.yml`, `visual-sweep.yml`: concurrency only
- `client/scripts/parity-affected.mjs`: no change needed (`--since` exists). If the base SHA isn't in the
  shallow history, the script's `git diff` fails loudly; the workflow checks it first.
- Reuse: `parity-nightly.yml` stays the full-coverage backstop.

## Verification
1. Push the workflow change to PR #28. It touches `.github/workflows/apple-ci.yml`, so the parity job
   decides its scope from the last green run. In the logs, confirm "Recipes (N)" is small, the base SHA
   it chose, and the cache restore on the second push.
2. Push a trivial follow-up commit and confirm the earlier run is cancelled, xcodegen takes about 10 s,
   and the cache keys hit.
3. Record step durations from both runs (`gh api …/jobs/<id>`) in the PR description, before and after.
4. Save this plan to `planning/apple-ci-duration-2026-12-15.md` once approved.

---
