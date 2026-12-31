# Notes

Note categories, filters, pins and program-date notes. Attachments are in [media](media.md).

Notes support goal/session/activity scoping and safe markdown media rendering. The Notes page groups
notes into four categories by where they were written (`services/note_filter_spec.py`
`CATEGORY_CONTEXT_TYPES`, mirrored in `utils/noteTypes.js` and checked against
`tests/fixtures/note_categories.json`): General, Goals, Sessions, Programs. One filter spec (quick-search words and phrases, keyword
conditions that each *contain* or *equal* a whole word/phrase combined all-or-any, categories, goals,
activities, pinned) is applied in SQL by `services/note_feed.py` for both the feed and its per-day heatmap.
"Equals" uses an escaped word-boundary match, so user text is never a pattern; there is no regex search.
Saved filters (`note_filters`, `services/note_filter_service.py`) are full specs, and every selected one is
AND-ed with the ad-hoc spec. Filter state lives in the URL (`hooks/useNotesPageFilters.js`); the side pane
holds the heatmap, search (whose right-edge button opens `FilterModal` to create or edit a filter), compact
saved-filter toggles and the remaining controls; active conditions show as badges beside the note count.
Goal and activity pickers are shared with the Sessions page through `components/common/FilterPickerModals.jsx`. `NoteTimeline` draws one rail whose node geometry comes from shared CSS variables.
The Notes page doesn't write notes. Feed pages are enriched in a fixed number of queries
(`services/note_display_context.py`: an activity note's recorded sets and plan note, goal paths,
program names), so cards never fetch per note.

A goal's Notes tab shows its own notes, notes on activities linked to it (directly or through a group) written
since the linking goal was created, and every note on an activity instance linked by hand, whatever its date
(`services/goal_note_read_model.py`; the iPhone ports it as `GoalNoteScope`).

`notes.context_type` is CHECK-constrained. Program-date notes (`program_date`: `program_id` plus
`calendar_date`, `services/note_program_dates.py`) belong to a date in a program, not a program day;
the day read model returns them as `detail.notes`. Notes are never pinned to the top (`pinned_at` is retired and
unread). An activity note can be pinned to the activity's next instance, a session note to the next
session (`carry_forward_at`). `services/note_carry_forward.py` owns that: a `before_flush` hook uses up
the pin (`carried_into_instance_id` / `carried_into_session_id`) when an instance of the activity, or a
session, completes in another non-quick session, in the same transaction, whichever path wrote it. `GET …/sessions/<id>/carried-notes` feeds Session Detail's `ActivityPinnedStrip`, which
also shows the plan's activity note. Guided goal reviews store `review_data`; the server derives the
note's text (`services/goal_review_content.py`). See
[Notes update](../../planning/notes-update-2026-11.md) and
[UI behaviour contracts](../../planning/ui-contracts-reference.md#notes-pins-carried-notes-and-program-dates). Analytics uses
a tenant-governed semantic catalog with structured queries and a flag-gated raw SQL path whose
parse-based relation/function allowlist, read-only savepoint, and optional least-privilege role are
described in [Analytics SQL boundary](../architecture/ANALYTICS_SQL_BOUNDARY.md) (default-deny
names and types, pinned `search_path`, in-database output budgets). Saved views are
separate from dashboard layout; registered visualizations provide explicit query explanations.
Goal analytics resolves explicit instance sessions through a bounded primary-key lookup;
keep that correlation to avoid quadratic joins when tenant statistics lag behind history imports.
