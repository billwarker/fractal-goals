# Session plans: overwrite templates, save the plan, planned durations

## Context

A session can be saved as a new template, but only its list of activities is kept, and an existing template can't be updated from a session. Plans on templates and program days cover sets, rounds, metrics, tags and notes, but not how long an activity should take. The up/down arrows on the program Days page also look like raw browser buttons.

**Outcome:** a good session can become, or replace, a template with its full plan. Planned durations work the same on templates, program days and in the session. Reorder arrows look the same across the app.

**Your decisions**
- A saved plan holds sets/rounds, durations, logged metric values and tags. It doesn't hold notes.
- In a session, a planned duration is a reference ("Plan 30m"). It never starts a countdown or completes anything.

## Where the code stands

| Area | Grade | Why | What S+ needs |
|---|---|---|---|
| Plan model and validation | A | One shape for templates, dated plans and sessions, checked on the server | Duration as a first-class field |
| Plan editors on the web | A- | Templates and program days share one editor | Duration, and a plan option for activities with no metrics |
| Save as Template | C | Drops sets, rounds, values and durations; can't update a template | Plan capture and overwrite |
| iPhone plan editor | C | **Circuit bug (below)** | The web's shape, checked by shared cases |
| Reorder arrows | D | About eight hand-made versions, two of them broken | One shared control per platform |

**Two bugs found while reading (from the code, not yet reproduced)**
- **Arrows:** `PlanItem.module.css` styles `.planItemActions > button`, but each arrow now sits inside a `Tooltip` span, so the rule misses it and the browser's grey button shows. Create Session's quick session has the same fault.
- **iPhone circuit plans:** `SessionPlans.swift` and `SessionPlanEditor.swift` store round values under `activities`; the server and web use `slots`. Values planned on the iPhone are dropped on save, and values planned on the web don't show there. Its limit is also 20 rounds against the web's 100. This must be fixed for circuit plans to work on all platforms.

## How it will behave

### Session Options
- **Save as Template** gains a checkbox, **Include the plan**, with the line "Sets, rounds, durations, logged values and tags". It is on by default.
- **Update [template badge]** is a new card below it:
  - It updates the template the session was made from, named by its badge. There is no picker, and no card without a template.
  - It has the same **Include the plan** checkbox.
  - A confirmation names the template and says what is replaced, and says so if an active program uses it.
- The template keeps its name, description, colour, history and program days. Only its sections and activities change.
- **With the plan off**, activities that were already in the template keep their existing planned values. Only the selection and order change.
- Saved program-day plans aren't rewritten. They offer "Pull changes", as they do for any template edit.
- Both actions need a connection, and first wait for the session's unsent edits so the template matches the screen.

### What goes into the plan
- Each logged set or round becomes a planned one, with its values and tags.
- Duration is the recorded time. An activity that wasn't timed keeps the duration it was planned with, if any.
- A set or round with nothing logged keeps the values it was planned with, so saving mid-session loses nothing.
- Deleted metrics, archived tags and removed circuit activities are left out, as Copy on the Days page already does.

### Planned duration
- One optional **Duration** field per activity and per circuit, at the top of its plan. It accepts what the timer accepts: `30m`, `1h30m`, `2:30`.
- It appears in the template builder and program-day plans. Activities with no metrics can be planned too.
- Plan summaries include it ("3 sets · 30m"). Days comparison shows the change in neutral colour, since longer isn't better or worse. Copy carries it, and logged sessions show their actual time there.
- In a session, the empty duration field reads "Plan 30m" instead of "Avg 28m". Once started, "(plan 30m)" shows with the timer. Circuits get the same.
- Quick sessions don't show the field, because they have no timers.

### Arrows
- One shared control: ↑ ↓ side by side in the template builder's bordered style, 28px on desktop, with larger touch targets on phones.
- Used in program-day plans, quick sessions, the template builder, circuit builder, goal sequences, activity groups and the tag manager.
- The Days sidebar and Session Detail's vertical rail keep their chevrons, because they sit in a different layout.

## Implementation

### 1. Planned duration: backend and shared rules
- `validators/prescriptions.py`: optional `duration_seconds` on activity and circuit prescriptions, a whole number from 1 to 86,400. A plan holding only a duration is valid. The schema stays at 1, and no migration is needed because plans are JSON.
- Session creation, dated plans and "Pull changes" already copy whole prescriptions; add tests for each.
- `client/src/utils/prescriptionModel.js`: `withPlannedDuration`, both normalizers and `summarizePrescription`.
- `planCopy.js`, `planComparison.js`, `loggedSessionPlan.js`: carry duration.
- Extend `tests/fixtures/prescription_cases.json` through `client/scripts/export-shared-model-cases.mjs`, with duration and circuit-round cases for Swift.

### 2. Save and overwrite: backend
- New `services/session_plan_capture.py`: pure functions that turn a session's serialized activities and circuit runs into prescriptions. The rules match `loggedSessionPlan.js` and `planCopy.js`, checked by a new shared fixture.
- `services/session_structure.py`: when the plan is included, write typed `items` with item keys. Today it writes the older `activities` list, whose prescriptions are never validated.
- `services/template_service.py`:
  - `create_template_from_session(..., include_plan=False)`. The default keeps older clients working as they do now.
  - `overwrite_template_from_session(...)`, reusing `update_template` for the lock, revision check, `template_changed` conflict, stats and event.
  - Reuse item keys by section, activity and position, so program-day plans keep their values on "Pull changes". Reuse section ids, so section averages survive.
- Routes in `blueprints/templates_api.py`: `include_plan` on `create-template`, and a new `POST /<root>/session-templates/<id>/overwrite-from-session` taking `session_id`, `include_plan` and `expected_revision`.
- Owner and soft-delete filters on both the session and the template.

### 3. Web desktop
- `prescriptions/PlanDurationField.jsx` (new), used by `PrescriptionEditor` and `CircuitPrescriptionEditor`. Parsing reuses `utils/timeExpressions.js`.
- `SessionOptionsModal.jsx`, `useSessionOptionsMutations.js`, `useSessionDetailController.js`: the checkbox, the update card, and the wait for unsent edits using the outbox's existing drain waiters.
- `SessionActivityTimer.jsx`, `CircuitRunTimerControls.jsx`: the plan hint.
- `common/ReorderButtons.jsx` (new) replaces the hand-made pairs. Delete `.miniMoveBtn`, the broken `.planItemActions > button` rules and other leftovers.

### 4. Web mobile
- Session Options buttons and the template list stack at full width; the list scrolls inside the modal.
- The duration field takes the plan's name/value row at 768px and below.
- `SessionTimerRow` shows "Plan 30m" in its idle field and "(plan 30m)" under the row, so the 44px row doesn't grow.
- Add the opened update form to `e2e/sweep/manifest.js`. Check 360, 390 and desktop widths.

### 5. iPhone
- `SessionPlans.swift`: use `slots` for circuit rounds, raise the limit to 100, add duration, and run the shared cases.
- `SessionPlanEditor.swift`: the duration field, which covers both the template builder and program days.
- `SessionOptionsSheet.swift`, `SessionDetailModel.swift`: the checkbox, the update card, and syncing before sending.
- `SessionActivityCard.swift`, `CircuitRunCard.swift`: the plan hint.
- One `FGReorderButtons` view replaces the separate versions in the matching screens.
- Update `components.catalog.json` and stamp the components after side-by-side captures.

### 6. Finish
- `./run-tests.sh sync-generated`; update `docs/domains/sessions.md` and `programs.md`; save this plan in `planning/`.

**Order:** arrows, planned duration, then save and overwrite. Each step ships on all three platforms, passes its checks and can be reviewed on its own. Everything stays uncommitted on the current branch until you ask.

## Verification

- **Backend:** duration limits; duration reaching a session from a template and from a dated plan; capture for sets, splits, flat metrics, circuits, untimed and half-finished sessions; overwrite with and without the plan; stale revision gives 409; another user's session or template gives 404; a dated plan keeps its values after overwrite and "Pull changes".
- **Shared cases:** the same fixtures pass in JavaScript and Swift, and Python for capture.
- **Browser tests, desktop and mobile:** plan a duration, start a session and see "Plan 30m"; log work, overwrite the template, reopen it and see the plan; plan a circuit duration on a program day and reload.
- **By eye:** web at 360, 390 and desktop in light and dark; the iPhone app in the simulator beside mobile web, including a circuit plan made on one and opened on the other.
- **Gate:** `./run-tests.sh changed` and `./run-tests.sh typecheck`.

## Limits and risks

- An older iPhone build that edits a plan will drop its duration, because it doesn't know the field.
- Circuit values planned on the iPhone before the fix were never stored, so they can't be recovered.
- Overwriting has no undo. The confirmation is the safeguard; "Save as Template" keeps the original.
- Not included: planning time per set or round, and other gaps in the iPhone's Days page, such as Copy being unavailable there.
