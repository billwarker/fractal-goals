# Remediation of gates G4 and G7 (2026-12-08)

**Who:** Agent A (me) makes these changes, at your request, instead of handing them back to Agent B. Wherever
the plan says Agent B, read Agent A; the gates become my own checks, reported to you. Agent B is paused on this
branch until R0–R7 land, then resumes with Item 5.

## Context

Agent B committed G3, G4 (`74e17533`), G7 (`df403e66`) and a fix-up for my G6/G1/G2 findings (`61cd93e5`), all on a
detached HEAD in `../fractal-goals-b`. My code review of G4 and G7 found:
- one feature lost (creating a circuit from the template builder);
- one decision overridden (the Query Console removed outright, where you chose to keep it behind its flag, `f65e9721`);
- one control that behaves differently from the web (minimize);
- one score drop (Analytics frames 100 → 75);
- G7 short of its acceptance on Agent B's own numbers.

This plan is what Agent B does next, in order, and how I'll audit it. Item 5 (Sign in and Create Session) stays
blocked until R1–R7 are signed off.

My full-suite re-run of `df403e66` (both platforms, both themes) is still capturing. Its numbers will confirm or
correct R4 and R6 before B starts on them, so treat their targets as provisional until I post them.

## Grade: G3–G7 as committed

| Area | Grade | Why |
|---|---|---|
| Fixing what the audit found (`61cd93e5`) | **A−** | Every G6/G1/G2 finding addressed; full-suite numbers this time; one explanation still to verify (the "paint is behind the footer" claim) |
| G4 code | **C+** | Good shared fixes (the date placeholder, colour input, spoken names), but one feature lost, one product decision overridden, a minimize that isn't the web's, a heading drawn twice |
| G4 measurement | **C** | Analytics frames fell 25 points and the commit went in anyway; the brief says no score drops |
| G7 code | **B+** | Week label, Days region, empty-day message and the calendar click are all right and cited |
| G7 acceptance | **D** | Programs 75% (target 80), contents 40 (target 80); the frames target was restated as 60/66 instead of 60/64 |
| Process | **C** | Commits still not on the branch; a gate committed past its own failing number; no gate report before moving on |

**Overall: C+.** Most of the code is solid, but G4 and G7 were declared done with acceptance failing in the commit
messages themselves.

## What S+ looks like
- No feature lost and no product decision reversed by a parity change.
- Each gate meets its acceptance, or stops and asks before committing.
- The numbers come from a full run, and are reproducible by me within noise.
- The commits are on the branch, rebased on the latest work.

## Remediation, in order

### R0. Land on the branch first
- Rebase `071a4301..df403e66` onto `feat/device-sync-native-apps` (now at `f65e9721`).
- The one expected conflict is `AnalyticsView.swift`'s header:
  - keep the new layout;
  - keep the Query Console inside it, behind `model.showsQueryConsole` (`AnalyticsModel.swift`);
  - don't delete it.
- Work on a branch, not a detached HEAD, from here on.

### R1. Restore circuit creation in the template builder (feature regression)
- On the web, a circuit is created from inside the activity picker:
  - `TemplateBuilderModal.jsx:561` passes `onCreateCircuitDefinition` into the picker;
  - `openCircuitBuilder('create', prepareCircuitDefinitionDraft(seed))` opens the builder.
- On the iPhone, `creatingCircuitForSection` (`TemplatesView.swift:192`) is never set now, so its sheet is dead code.
- **Fix:** give `FGActivityPickerModal` the same "create circuit" entry the web's picker has, when the caller passes
  a handler. TemplatesView passes one that sets `creatingCircuitForSection`.
- **Accept:** from Templates → Edit → a section's "+ Add Activity", a circuit can be created and appears in the
  section.
  - Add a recipe checkpoint for the picker's create entry, on both platforms.
  - `templates.edit` gains no missing or extra parts.

### R2. Minimize as the web does
- Web (`ProfileWindow.jsx:388-430`):
  - each window has its own `isHeaderMinimized`;
  - minimizing hides the whole window header;
  - a "Restore analytics panel header" button and the close button take its place.
- **Fix:**
  - keep the flag per pane (on `AnalyticsModel` or keyed by pane index), not one shared `@State`;
  - hide the header row with the controls, not only the title;
  - add the restore button with the web's name.
- **Accept:**
  - a new `page.analytics` checkpoint after minimize, matching the web's parts;
  - with two panes, minimizing one leaves the other's header in place.

### R3. Close and split, checked against the web
- **Close:** `disabled={!canClose}` on the web. B's version matches, so keep it.
- **Split:** the web opens a menu (Split Vertical / Split Horizontal). On a phone only stacking makes sense.
  - Either show the same menu with one item, or record a deviation with its reason for my sign-off.
  - Don't leave it silent.
- At 3 panes, Split does nothing on the iPhone. Disable it at the limit, as the web's control state does.

### R4. Bring Analytics frames back to 100
- After G4, frames fell from 100 to 75: one or more Analytics surfaces (recipe × theme) no longer sit within 2pt.
- Find which from the full diff. The likely causes:
  - the header's new vertical padding (`md` → `sm`);
  - `windowInsetH = 21`, a sum of two web values: cite both, or derive it;
  - the two-column category grid's height.
- **Accept:** Analytics frames 100 (as before G4), contents ≥ 42, no recipe's pixel score below its recorded one.

### R5. One fractal-card title, not two
- `SelectionView.swift` now draws the card name twice: a visible heading and a button with a transparent copy over
  it.
- **Fix:** one `Text`, exposed as two accessibility elements through `.accessibilityRepresentation`, or use the
  heading for VoiceOver and put the button's tap on the title row. Keep the measured boxes.
- Restore a pressed state on the card: the web's `.card:active` / hover maps to the shared pressed style, not
  `onTapGesture`.
- **Accept:** `page.selection` keeps missing 0 / extra 0 / moved ≤ 4; the card dims when pressed.

### R6. Finish G7's acceptance
- **Frames:** the plan's target is ≥ 60 of 64. If the denominator is now 66 because `programs.calendar-select` runs
  on the web, report it as 60/66 and say so, then reach ≥ 62/66 (the same share).
- **Contents:** 40 against a target of 80. Work the `programs.*` checklist's biggest causes first, as Item 1 did:
  one cause repeated down a list. Post the top five causes with their part counts before fixing.
- **Programs ≥ 80%** on the formula.
- If 80 isn't reachable without new features, stop and post the remaining causes for my call. Don't commit below
  acceptance.

### R7. Small fixes
- **Empty-day spoken text:** `ProgramDaysView.swift` joins title and detail with no space ("…yetCreate…"). Join them
  with ". " and accept the message by the web's normalized text, or fix the runner's message normalization if that's
  what forced it.
- **G1 paint:** B says the remaining paint differences in `sessions.filter-goal` and `notes.filter-goal` come from
  rows sitting behind the footer. Prove it:
  - add a checkpoint that scrolls those rows into view;
  - the paint differences must clear there;
  - if they don't, fix them.

## Order and gates
1. R0, then one gate report. I check that the branch builds, the Query Console is flag-gated, and the suite is
   unchanged.
2. R1, R2, R3, R5 in one commit (gate **G4b**).
3. R4 (gate **G4c**). It may share G4b's commit if the cause turns out to be the same.
4. R6 and R7 (gate **G7b**).
5. Then Item 5, as planned.

Each gate report has:
- the commit;
- the full-suite `parity-assess` table (after a full `surface-diff`, both themes);
- before and after checklists for the recipes touched;
- the checks' output;
- for R1 and R2, a capture of the new checkpoint on both platforms.

## Rules restated (from the brief, with two added)
- **Added: a parity change never removes a feature or reverses a product decision.** If matching the web seems to
  need it, stop and ask.
- **Added: a gate whose acceptance fails isn't committed as done.** Commit work in progress as WIP, or post the
  blocker.
- Budgets only fall; deviations need my sign-off; no `--update` to hide a drop.

## Critical files
- **Analytics:** `apple/FractalKit/Sources/FractalUI/Analytics/AnalyticsView.swift`,
  `FractalFeatures/Analytics/AnalyticsModel.swift`; web `client/src/components/analytics/ProfileWindow.jsx`.
- **Templates and picker:** `FractalUI/Activities/TemplatesView.swift`, the `FGActivityPickerModal` source; web
  `client/src/components/modals/TemplateBuilderModal.jsx`.
- **Selection:** `FractalUI/Selection/SelectionView.swift`.
- **Programs:** `FractalUI/Programs/ProgramsView.swift`, `ProgramDaysView.swift`, `ProgramCalendarToolbar.swift`.
- **Data:** `tests/fixtures/surface_recipes.json`, `apple/surface-scores.json`, `apple/parity-deviations.json`.

## Verification (Agent A, per gate)
- Re-run the gate's recipes on both platforms from the commit in my worktree (`a-build`, server 8018), plus the full
  suite at G7b.
- Reproduce B's numbers within noise (pixels ±0.01).
- Look at 3–5 captures side by side, including the new minimize and circuit checkpoints.
- On the simulator:
  - create a circuit from the template picker;
  - minimize and restore with two panes;
  - check the Query Console shows only with `analytics_sql_explorer` on.
- `swift test`, the iOS build, `check-components`, `check-parity`, `check-native-literals`, `check-native-reuse`,
  `generate-web-css --check`.

When approved, the plan is saved to `planning/parity-remediation-agent-b-2026-12-08.md`, with a paste-ready brief
for Agent B.
