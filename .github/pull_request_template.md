## What and why

<!-- The change, and the problem it solves. Link the planning/ doc if there is one. -->

## Every platform

Each feature ships on all three, or the PR says why not (planning/inheritance-and-flowtree-time-2026-12.md, Phase 0).

- [ ] **Web desktop**: built and checked
- [ ] **Web mobile** (≤768px): built and checked; new pages, modals and sheets listed in `client/e2e/sweep/manifest.js` (`components`)
- [ ] **iPhone**: built from `apple/components.catalog.json` and stamped (`node client/scripts/parity-stamp.mjs <id>`), or acknowledged in `apple/parity-pending.json` with a reason and an issue
- [ ] `node apple/scripts/check-components.mjs --since origin/main`, `check-api-coverage.mjs` and `check-parity.mjs` pass

## Verification

<!-- Tests run, screenshots side by side (apple/scripts/parity-capture.sh). -->
