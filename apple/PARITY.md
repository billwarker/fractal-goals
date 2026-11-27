# iPhone parity with mobile web

The iPhone app matches mobile web screen by screen (ADR 0006): each native screen has the same features,
concepts and modes as the mobile-web screen it replaces, and nothing mobile web lacks. A screen not yet
native is the mobile web build inside the app, so the app is complete from the first build.

Features are judged against the web screen, and so is the look: `apple/scripts/parity-capture.sh` captures
mobile web and the app on the same seeded account at the same size for side-by-side comparison.

`node apple/scripts/check-parity.mjs` (CI) fails when a route in `client/src/FractalRoutes.jsx` or a surface
in `client/e2e/sweep/manifest.js` has no row here, when a row names one that no longer exists, or when a
screen marked **native** has an unticked feature.

Statuses: **native** (every feature below is ticked), **in progress** (native, some features still
embedded or missing), **web** (the embedded mobile web, for now), **web only** (stays the web: not part of
the signed-in phone app, or admin).

## Routes

| Route | Status | Screen |
|---|---|---|
| `/:rootId/goals` | in progress | Goals |
| `/:rootId/programs` | web | Programs |
| `/:rootId/programs/:programId` | web | Programs |
| `/:rootId/programs/:programId/blocks` | web | Programs |
| `/:rootId/sessions` | in progress | Sessions |
| `/:rootId/analytics` | web | Analytics |
| `/:rootId/notes` | in progress | Notes |
| `/:rootId/logs` | web only | Logs (admin) |
| `/:rootId/session/:sessionId` | web | Session Detail |
| `/:rootId/create-session` | web | Create Session |
| `/:rootId/manage-session-templates` | web | Templates |
| `/:rootId/manage-activities` | web | Activities |

## Surfaces

| Surface | Status | Screen |
|---|---|---|
| `landing` | web only | Landing page |
| `landing-waitlist` | web only | Landing page |
| `demo-goals` | web only | Live demo |
| `demo-session` | web only | Live demo |
| `demo-signup` | web only | Live demo |
| `auth-login` | in progress | Sign in |
| `selection` | in progress | Selection |
| `goals` | in progress | Goals |
| `goal-detail` | web | Goals |
| `goal-detail-completed` | web | Goals |
| `sessions` | in progress | Sessions |
| `quick-session-modal` | web | Sessions |
| `session-detail` | web | Session Detail |
| `create-session` | web | Create Session |
| `create-session-quick` | web | Create Session |
| `create-session-quick-selector` | web | Create Session |
| `programs` | web | Programs |
| `program-calendar` | web | Programs |
| `analytics` | web | Analytics |
| `notes` | in progress | Notes |
| `logs` | web only | Logs (admin) |
| `manage-activities` | web | Activities |
| `manage-templates` | web | Templates |

## Screens

### Sign in

From `components/modals/AuthModal.jsx`.

- [ ] Looks like mobile web: matches it side by side in `apple/scripts/parity-capture.sh` (type, spacing, colours, controls)
- [x] Log in with username or email and password; the same required-field errors
- [x] Forgot password: asks for the email above, sends the reset link, the same messages
- [x] Sign up with username, email, invite key and password; at least 8 characters
- [x] The 16+ and Terms and Privacy consent, required, recorded against the bundled document versions
- [x] Straight in after signing up; "Account created! Please log in." when that fails
- [x] "You're offline. Connect to log in / create an account."; the same wording for network, timeout and server errors
- [x] Stays signed in on this device (the app has no "Remember me": it always remembers, in the Keychain)
- [ ] An invite link (`?invite_key=&email=`) opens sign-up filled in
- [ ] Reset password from the emailed link (`/reset-password`)

### Selection

From `pages/Selection.jsx`, at phone width.

- [ ] Looks like mobile web: matches it side by side in `apple/scripts/parity-capture.sh` (type, spacing, colours, controls)
- [x] Header logo in the top fractal's level shape and colours (the last opened, else the highest level's SMART goal), with "FRACTAL GOALS" over it
- [x] Welcome, username; SETTINGS and LOGOUT; ADMIN for admins
- [x] A card per fractal: name, level name, level icon (SMART or not), created date; opening it remembers it
- [x] Delete a fractal, confirmed by typing "delete" (online, as on the web)
- [x] Works offline from the phone's copy (levels included)
- [ ] New Fractal opens the goal form natively (the web's for now)
- [ ] The SMART header icon animates when Settings → Appearance turns animated icons on

### Goals

From `pages/FractalGoals.jsx`, `FlowTree.jsx` and `components/flowTree/` at phone width.

- [ ] Looks like mobile web: matches it side by side in `apple/scripts/parity-capture.sh` (type, spacing, colours, controls)
- [x] Hierarchy mode, phones' default: the web's positions (28 pt per level, 84 pt per row)
- [x] Hierarchy mode drawn as the web draws it: fitted to the screen below the options bar, pinch and pan, step connectors, coloured by recent practice (blue, from the server's evidence, kept for offline) and completion
- [ ] The options bar ("HIERARCHY VIEW" / "TREE VIEW"): drawn as the web's, the mode toggles native; "+" opens the web's Goals page until the options are native
- [ ] "+ Add Child Goal" / "+ Add Immediate Goal" under each open goal: shown; opens the goal on the web until the goal form is native
- [x] Children in the server's order, then the level's `sort_children_by`, sequenced siblings together with step numbers
- [x] Each goal's level icon and colours (SMART or not); completed goals in the completion colour with their date
- [x] "Age" and the due date, coloured soon and overdue, in the user's timezone
- [x] The mobile header as the web's: the fractal switcher, the session action (+ ADD SESSION, or the session in progress or paused), the five sections with the current one underlined, Settings and Exit
- [x] Works offline from the phone's copy
- [x] Tree mode: dagre's layout ported (`TreeLayout`, pinned to the web's positions by `tests/fixtures/flow_tree_layout_cases.json`), straight edges between icons, active branches glowing with the dashed flow to the root, fitted to the screen, pinch and pan
- [x] Switching between hierarchy and tree, kept per device as the web keeps it
- [ ] The view options (hide completed, hide or fade inactive goals) and saved surface layouts
- [x] Goal Detail natively (pass 1): the panel edged in the goal's colour, its header (icon, name, SMART letters, Active / Inactive / Paused by practice, created, due or completed, age), the tabs
- [x] Goal Detail's Details tab: the description, associated programs, Analytics, how the goal completes
- [x] Goal Detail's Notes tab: goal notes, activity instance notes and children's notes as `filter_goal_notes` chooses them, on the notes timeline; adding a goal note (queued, offline too)
- [x] Edit: name, description and due date, sending only what changed (queued, offline too)
- [ ] Goal Detail's Timeline tab (its heatmap and evidence feed) and Activities tab (the associator): open the goal on the web for now
- [ ] Options (complete, pause, sequence, review, delete) and "+ Add …": open the web for now
- [ ] Charts, the completion condition's progress and child icons, a threshold's sentence, description media, the composer's template and attachment buttons
- [ ] Adding a child goal from the tree
- [ ] Scoping to a program
- [ ] ASK AI in the header, when the agent is on

### Sessions

From `pages/Sessions.jsx` and `components/sessions/` at phone width.

- [x] Looks like mobile web: matches it side by side in `apple/scripts/parity-capture.sh`, light and dark, 390 and 440 pt
- [x] The default query: the last 90 days, newest first, ten at a time with "Showing N of M sessions" and Load More
- [x] Manage Session Templates and Manage Activities, in a row that scrolls sideways (they open the web)
- [x] Every session as its full card (SessionCardExpanded): template badge or name, status, program, start, end, last modified and duration in the user's timezone
- [x] "Completed in Session": the goals reached, by level then name, in the completed colour; each opens the goal (on the web)
- [x] Sections with their times (worked, else planned), each activity's group, average, time and tags
- [x] Sets with their values, splits side by side, per-set yields and the totals rail (yield, best set, totals), with the change from last time, as `utils/progressAggregations.js`
- [x] Single values, circuits with their rounds, quick sessions' activities, session notes
- [x] Tapping a card selects it; the name opens the session (on the web); the quick session's sheet opens on the web
- [x] Deleting a session: the same confirmation, counting its notes; online only, as on the web
- [x] Works offline from the phone's copy (deleting needs a connection)
- [x] Show Filters opens the query pane as the web's bottom sheet (backdrop, drag the handle down, Hide), with "10 of 15 sessions · last 90 days" and Reset Filters
- [x] The heatmap (sessions or minutes per day across the range), choosing a day from it, "Show all days"
- [x] Time range presets and a custom range; duration greater or less than; sort by session date or last modified, newest or oldest first
- [x] The query applied to the phone's copy as `services/session_filters.py` applies it, offline too: the range in the user's timezone, duration, activities, and goals via their activities (own, groups and subgroups, descendants, an inheriting parent's) or direct links
- [x] Filter By Activity and Filter By Goal pickers: search, select all of a group, hide completed goals, Clear, Cancel, Apply
- [ ] The goal picker's ancestor and descendant arrows, and its connector lines (a plain indented list for now)
- [ ] The query kept in the page's address, so it survives leaving and coming back (the web keeps it in the URL)
- [ ] Wide layouts (768 pt and up: the sections side by side, the filters pane beside the list)

### Notes

From `pages/Notes.jsx` and `components/notes/` at phone width.

- [x] Looks like mobile web: matches it side by side in `apple/scripts/parity-capture.sh`, light and dark, 390 and 440 pt
- [x] The timeline: one rail through the days ("Today ·", "Yesterday ·" in the user's timezone), 25 notes at a time with Load more
- [x] A session's notes under its template badge and node, on a bracket in its colour, with the count; notes on one activity under a lightning node, several under one header
- [x] Notes outside a session on their goal's icon (the completed colour once done), an activity's or a program's node
- [x] Each note's heading (goal name, "Goal Completion:", "Goal Review:" with its status, program and date in their colours, set), its kind, its pin label, context badges, time and markdown text; a review's answers
- [x] The context line: a goal's path, the set's values, "Open session / goal / program", the activity's recorded sets with the noted one marked, the plan's note
- [x] The display context the server adds (`serialize_note_display`, `note_display_context.py`) worked out from the phone's copy, so it reads the same offline
- [x] "···": edit inline and delete (queued, offline too), pin to or unpin from next time (online, as on the web)
- [x] The count stays for VoiceOver in the page header, hidden visually as on the web
- [x] Show Filters opens the filter sheet ("N notes shown", Reset Filters, Hide), as on Sessions
- [x] The heatmap (notes per day from the first match to today), choosing a day, "Show all days"
- [x] Search (every word or "quoted phrase", in the text or an attachment's name), committed once typing pauses
- [x] Saved filters: choose several (a note must match all), create one from the search, edit and delete it (online, kept for offline); its keyword conditions (contains, or equals a whole word), match all or any, categories and links
- [x] Categories (Goals, Sessions, Programs), and the activity and goal pickers
- [x] The query applied to the phone's copy as `note_filter_spec.py` and `note_feed.py` apply it, offline too
- [ ] The query kept in the page's address (the web keeps it in the URL)
- [ ] Opening a goal note's goal and a review's form natively (they open the web)
- [ ] Media attachments and video embeds; attaching pictures, video or audio
- [ ] Wide layouts (768 pt and up: the filters pane beside the feed)
