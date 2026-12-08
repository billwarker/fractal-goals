# Brief for Agent B: the parity burn-down (2026-12-08)

You're Agent B. You implement items 1 to 7 of `planning/parity-burndown-agent-b-2026-12-08.md`. Agent A audits:
A doesn't build these items, A checks them.

Read first:
1. `CLAUDE.md`, and `apple/PARITY.md`'s "Components and the process for parity work".
2. `planning/parity-burndown-agent-b-2026-12-08.md`: the items, their acceptance numbers, the rules and the gates.

Where things stand: about 68% parity overall (`node client/scripts/parity-assess.mjs`). The target is ≥ 82%, with
no screen below 75%.

## How to work
- **Your own worktree and server.**
  - `git worktree add ../fractal-goals-b HEAD`. Build and test there, not in the shared checkout.
  - Start your own test server: `cd client && BROWSER_SERVER_PORT=8017 python3 ../scripts/browser_test_server.py`.
  - Pass `PARITY_BASE_URL=http://127.0.0.1:8017` to the runners, and give captures their own output directory.
- **Order:** item 6 (UUID test fractal) first. Then 1 and 2 side by side, then 3, 4 and 7, then 5.
- **Each item:**
  1. Run its recipes on both platforms and save the checklist as `-before.md`:
     - `node client/scripts/surface-recipes.mjs --only …`
     - `apple/scripts/surface-capture.sh <dir>`
     - `node client/scripts/surface-diff.mjs --native <dir> --only … --checklist …`
  2. Fix.
  3. Save the same checklist as `-after.md`, and run `node client/scripts/parity-assess.mjs --only "<screens>"`.
  4. Run `swift test`, the iOS build, `check-components`, `check-parity`, `check-native-literals`,
     `check-native-reuse` and `generate-web-css --check`.
  5. Commit, with before → after counts (frames, contents, pixels, states) in the message.
- **Rules:**
  - Fix shared components rather than patching screens.
  - No hand-set sizes; use specs, `WebCSS`, or cited constants.
  - Budgets only fall, and raising one needs a reason in the commit.
  - No green by declaration. A deviation needs Agent A's sign-off, and a `stateDecisions` entry needs a reason.
  - Don't `--update` a lower score to pass the ratchet unless the change is intended and said so.
- **Gates:** after each item's commit, post a gate report:
  - the item;
  - the commit hash;
  - the before and after checklists (paths);
  - the `parity-assess` rows for the screens touched;
  - the checks' output.

  Then wait for Agent A's sign-off or findings before the next dependent item. Findings come back as numbered
  failing checkpoints; fix those first.

## The items, briefly (details and acceptance numbers in the plan)
1. **Goal picker rows** (Sessions, Notes and Activities goal pickers). Each goal-name button is offset 24pt per
   depth level and is 16.5pt taller: the iPhone's element is the indented row, the web's is the name alone. Also
   `activities.associate-goals`: its surface takes in the builder behind it, and some "Select …" toggles are
   missing.
2. **Declare states:** add `"states"` to every recipe and checkpoint outside Settings and New Fractal, and record
   reasoned `stateDecisions` for states a phone can't have. Programs first.
3. **Sessions filter sheet:** heatmap days missing and offset 84pt; the same window and columns as the web, each
   day named as the web names it.
4. **Focused fixes:**
   - the fractal list's card headings and card button boxes;
   - the Templates builder's section reorder buttons and colour swatches;
   - the Analytics page's empty view, split, minimize and close controls;
   - the Goals tree's node names;
   - the shared date field's empty placeholder, which Chrome draws in the field's text colour.
5. **Sign in and Create Session recipes:** a `"session": "signed-out"` recipe option in both runners, then the
   recipes, then fixes.
6. **A UUID for the test fractal:** the web reads a fractal's levels only from UUID paths. One constant per
   language across the seeds, runners, e2e specs and the app's test code; reseed; the e2e sweep must pass.
7. **Programs, from the audit:**
   - the Days view region and empty-day message;
   - `programs.calendar-select` on the web;
   - "Week 3 of 4";
   - scores for all 24 Programs recipes;
   - then the checklist.
