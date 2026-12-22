# Goal create and delete: S+ on web and iPhone

## Context

The desktop goal-creation redesign (076c17cc) shipped, and the iPhone/mobile-web parity work for it is uncommitted. An audit on 2026-12-21 found that the iPhone work isn't ready, and that both platforms sit on a create/delete path that can duplicate goals, lose choices or delete a whole fractal.

The outcome we want: creating a goal either saves everything or nothing, online or offline. Deleting is clear, safe and reversible. The iPhone matches mobile web, with checks that keep it that way.

## Grades today

| Area | Grade | Why | S+ means |
|---|---|---|---|
| Create: data integrity | D | Three separate requests; double-tap makes two goals; a failed step loses choices or invites a duplicate | One request, one transaction, safe to retry |
| Delete: safety | D | The root goal deletes like any other and skips fractal cleanup; no undo | Root protected, true impact shown, Undo works |
| Desktop create UX | B+ | Good step flow and live preview; weak errors, drafts lost on close | Errors take you to the field; drafts are protected |
| Mobile web create UX | B | Sound at 390 and 320 px; Cancel closes everything | Same behaviour as desktop, no wrapping or hidden actions |
| iPhone parity | D+ | Doubled labels, silent Create, wrong SMART badge, reversed sequence | Recipe-checked match, shared rules |
| Tests and parity checks | C | Web is well tested; new Swift logic has no tests; component check fails | Every rule tested; checks pass with no new backlog |
| **Overall** | **C** | | **S+** |

## Decisions

Confirmed by you:
- **A new goal goes last** in a sequence by default, so the current goal stays active. Web changes to match.
- **Undo after delete is in scope.**

My defaults; edit them here if you disagree:
- **Finish** returns to the parent goal on both platforms, as web does today.
- **iPhone Goal Detail → Activities** goes back to the list with "+ Associate Activities", as on mobile web.
- **Undo** is offered in the toast; the server accepts it for 24 hours.
- Activities and groups made during creation stay in the library if the goal is cancelled. The discard prompt says so.

## Phase 1: One safe create request (backend)

Extend `POST /<root_id>/goals` instead of adding a second endpoint. It already accepts a client-chosen `id` (`blueprints/client_ids.py`) and `Idempotency-Key` (`blueprints/idempotency.py`).

- **New optional fields:** `activity_ids`, `group_ids` and `sequence: { track_id?, goal_ids }`. `goal_ids` includes the new goal's own client `id`, so a sequence requires an `id`.
- **Schema:** a subclass of `GoalCreateSchema` in `validators/goals.py`, used only by this route, because the agent builds on the base schema.
- **Service:** `create_fractal_goal` in `services/_goal_crud.py` does everything in one transaction and rolls it all back on any error.
  - Extract the body of `set_goal_associations_batch` (`services/activity_association_service.py`) into a helper that doesn't commit, and use it from both places.
  - Call the existing `create_track` / `set_track_steps` with `commit=False` and `pending_events`. Events go out only after the commit.
  - Take locks in one order everywhere: root, then parent, then activities. Creates already had a parent-lock deadlock.
- **Unknown or deleted activity and group ids** return an error naming the field, rather than being ignored as the batch route does.
- **Threshold activity:** always kept in the goal's links. The batch route applies the same rule: removing the activity a threshold depends on returns an error that names it.
- **Sequence levels:** `_validated_steps` compares the level's canonical type, not `level_id`, so customised levels work. Update `GoalSequenceSubView.jsx` and the native `sequenceCandidates` to the same rule.
- **Impossible completion:** reject "all child goals" for a level that can't have children, on create, update and convert.
- **Errors** carry `field` and `code`, so clients can open the right step.
- **Compatibility:** all new fields are optional, so older clients keep working. Deploy the server before the clients.

## Phase 2: Safe delete and Undo (backend)

- **Root guard:** `delete_fractal_goal` refuses a root goal with 409 `root_goal_delete`. Check the older `DELETE /goals/<goal_id>` route and apply the same rule.
- **Delete preview:** `GET /<root>/goals/<id>/delete-preview` returns the counts of descendants and notes, the linked activity and group names, and the next sequence step. It reuses `goal_subtree_ids`.
- **Parent state:** deletion updates the parent's `row_version` and rechecks a parent that completes through its children, using the existing `reconcile_goal`. A newly met condition is reported for you to confirm, never completed silently.
- **Undo:**
  - Migration: a `goal_deletions` table holding the root, goal, user, time, exact goal and note ids, and a sequence snapshot.
  - The delete response returns `deletion_id`. `POST /<root>/goal-deletions/<id>/restore` brings back only the rows that deletion removed.
  - Restore checks ownership, the 24-hour window, that the parent is live, child limits and quota. Repeating it is harmless.
  - The sequence is rebuilt only if its other members haven't changed since. Otherwise the goal returns unsequenced and the response says so.
  - A daily purge removes expired records, following the idempotency-record purge.
- **First check in this phase:** confirm that the sync feed can bring a deleted goal back in the iPhone mirror. If it can't, fix that before adding Undo to the UI.

## Phase 3: Web create and delete

- **Single submit:** `handleSave` in `GoalDetailModal.jsx` sends one payload. Remove the create-mode calls to `persistAssociations` and `persistDraftSequence`.
- **Double submit:** a synchronous in-flight guard plus a disabled "Creating…" button. The client `id` belongs to the draft, so a retry can't duplicate. A `client_id_taken` reply with `already_created` counts as success.
- **One toast:** keep one named success message and remove the duplicate from `GoalsContext.jsx`. Don't hold the form open while unrelated queries refresh.
- **Offline:** `queueGoalCreate` in `offline/recordOps.js` carries the new fields, and the placeholder shows links and sequence.
- **Errors:** jump to the first step with a problem, focus the field and mark that step in `GoalCreateStepper`. Server errors use the same path.
- **Level rules up front:** show a required description and a full parent before the user starts. Changing level resets a completion rule or "Add child" choice that no longer applies, with a short note.
- **Draft protection:** closing, tapping outside or pressing Escape with changes asks "Discard this goal?" using `ConfirmationModal`. An untouched form closes at once.
- **Sequence:** the new goal is added last in `GoalCreateSequenceSection.jsx`; dragging still reorders. The preview tree agrees.
- **Mobile web:** Cancel from Add Child returns to the parent. "+ Create" stays on one line at 320 px, and Add Selected stays visible in the footer.
- **Delete screen:** use the delete preview for true totals and remove the repeated note and child counts. Block a second tap. Hide Delete on the root and point to deleting the fractal instead. Show Undo in the success toast. Keep the in-progress tree highlight.

## Phase 4: iPhone logic (`FractalFeatures/Goals`)

- **`createChild`** submits one queued `record.goal.create` with links and sequence. Remove `syncNow` and both `OnlineAction.send` calls. `RecordOps.goalCreate` builds a placeholder with the links. The draft keeps one `id` across retries.
- **SMART badge:** delete `draftSmart`'s own rules and pass a draft goal to the existing `SmartGoals` in FractalDomain. A new shared fixture, `goal_smart_draft_cases.json`, runs on web and Swift.
- **Validation:** Create opens the step with the problem and shows the message, as on web.
- **Sequence draft:** several siblings, joining a sequence, reordering, and Active/Waits/Done. Shared cases in `goal_create_sequence_cases.json`.
- **Activities:** link an activity made or copied during creation. The parent filter includes linked groups, subgroups and ancestors. Add the inherit-from-parent choice.
- **Delete:** the button waits for the preview, uses the same totals and names, and offers Undo. Hide it on the root.
- **Finish** returns to the parent.

## Phase 5: iPhone visuals (`FractalUI/Goals`)

Follow "Components and the process" in `apple/PARITY.md`. Build from the catalogue and add no new hand-set sizes.

- Remove the doubled labels on Name, Description and Type delete to confirm.
- Rebuild the Activities step: Total/Direct/Children/Parent counts, the inherit checkbox and a full "Add Selected (n)" label.
- Rebuild the Sequence step: a row for the new goal, statuses, reorder handles, web's wording and the hint under "After creating".
- Restore the Goal Detail → Activities list and footer button.
- Footer: size buttons to their labels so none truncate, including "Next: Completion →".
- Level tabs say "Short Term", as on web. The disabled Delete button is readable in both themes.
- Discard prompt matches web.
- VoiceOver labels, 44 pt touch targets and larger text sizes on every new control.

## Phase 6: Tests and parity records

- **Backend:**
  - All-or-nothing create, with a failure forced at each stage
  - Replay and two simultaneous creates under one parent
  - Customised levels, the threshold link and impossible completion
  - Root guard, delete preview, and restore (including changed sequences, limits and other users' goals)
  - Migration up and down
- **Web unit tests:** submit guard, one toast, error jump, offline payload, discard prompt, sequence order.
- **Playwright:** a new `goal-create-delete.spec.js` for the full create, double-tap, server error, offline then sync, and delete then Undo, at desktop, 390 and 320 px.
- **Swift:** queued create, failure and retry, SMART and sequence fixtures, parent filter, delete and restore.
- **Recipes:** all four create steps, the error state, linked and sequenced states, Activities and Delete. Update `ParityCaptureTests.swift` for the restored and renamed buttons.
- **Records:** refresh the catalogue and specs, then update `PARITY.md`. Mark a component as matched only after comparing captures. Update `index.md` for the create transaction and goal restore.

## Order and safety

1. The root guard and the web double-submit guard go first: they are small and stop the worst harm.
2. Then phases 1 to 6 in order. Phases 4 and 5 wait for phase 1, because it replaces the save code they use.
3. The tree has uncommitted work, some of it from another session. I'll re-read each file before editing, keep the delete-preview highlight, and commit nothing until you've reviewed and asked.
4. On approval, I'll save this plan as `planning/goal-create-delete-s-plus-2026-12-21.md`.

## Verification

- **Backend:** `./run-tests.sh` backend suite, which uses the isolated runner and leaves the shared test database alone.
- **Web:** `npx vitest run`, lint, contrast and maintainability checks. Rebuild `client/dist` before Playwright and use a free port.
- **iPhone:** `swift test` in `apple/FractalKit`, a simulator build, `check-components.mjs`, `check-native-literals.mjs` and `npm run parity:surfaces`.
- **By eye:** side-by-side mobile web and iPhone captures of every step, in light and dark, at several widths.
- **Replay the audit:** each finding is repeated against the finished build and recorded as fixed, with evidence, in the saved plan.

## Done when

- No tap, retry, lost connection or server error can leave a duplicate or half-saved goal.
- A root goal can't be deleted as an ordinary goal, and any other deletion can be undone.
- Every audit finding is closed or explicitly deferred by you.
- All suites and parity checks pass, with no additions to the parity backlog or literal budget.

## Audit replay (2026-12-21)

Tests named here: *links* = `tests/integration/test_goal_create_links_api.py`, *undo* = `tests/integration/test_goal_delete_undo_api.py`,
*flow* / *host* = `client/src/hooks/__tests__/useGoalCreateFlow.test.jsx` / `useGoalCreateHost.test.jsx`, *e2e* = `client/e2e/goal-create-delete.spec.js`,
*swift* = `GoalCreateTests.swift`, *journey* = `GoalCreateDeleteTests.swift` (simulator).

| Finding | Now | Evidence |
|---|---|---|
| Root goal deletable | Refused; the form points to deleting the fractal | undo, e2e, journey |
| Double tap makes two goals, two toasts | One goal, one message | flow, e2e, links (replay, simultaneous), swift |
| Create not all-or-nothing | One request, one transaction; offline it waits as one change | links (nothing left when any part is refused), e2e offline, swift |
| Threshold activity unlinked | Always kept; removing it is refused by name | links |
| Customised levels can't be sequenced | Compared by type | links |
| iPhone Create silently does nothing | Opens the step and shows the message | swift, `goals.create.error` recipe |
| iPhone SMART badge wrong | Shared rules | `goal_smart_draft_cases.json` on both |
| iPhone sequence reversed, one sibling only | New goal last, several siblings, reorder | `goal_create_sequence_cases.json` on both, journey |
| Activity made on the way not linked | Linked, and shown under the parent filter | swift |
| Delete available before its choices load | Waits for the preview | `goals.detail.delete-loading` recipe |
| Finish goes elsewhere on iPhone | The parent, on both | flow, journey |
| Doubled labels, missing counts, inherit choice and statuses; clipped labels; unreadable disabled Delete; missing Activities list | Rebuilt from the web's components | `goals.create.*`, `goals.detail.delete*`, `goals.detail.activities` recipes |
| Mobile web Cancel closes everything | Returns to the parent | host |
| 320 px: "+ Create" wraps, Add Selected hidden | One line; stays in view | e2e at 320 px |
| Lost drafts | "Discard this goal?" | host, e2e, journey |
| Errors don't say which step | Step marked, opened and focused | flow, e2e |
| Goals that can't complete | Refused by the server; the form resets the choice | links, flow |
| Late level rules | Shown up front | flow, swift |
| Leftover activities and groups | Kept on purpose; the discard prompt says so | swift, journey |
| Delete counts direct children only | Totals from the server | undo |
| No undo | Undo for 24 hours | undo, e2e, journey |
| Web Delete takes a second tap | Blocked while deleting | `GoalDeleteConfirmSubView.test.jsx` |
| Parent completion not rechecked | Reported, never completed silently | undo |

Found and fixed on the way: the "Offline" badge covered desktop Create; Create and the step names were cut off in the
desktop side pane; iPhone footers sat too high and side panes slid over them.

Open: the "Outside program" badge isn't in the iPhone sequence views.
