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
- [ ] The "HIERARCHY VIEW" bar: drawn as the web's; Tree and "+" open the web's Goals page until tree mode and the options are native
- [ ] "+ Add Child Goal" / "+ Add Immediate Goal" under each open goal: shown; opens the goal on the web until the goal form is native
- [x] Children in the server's order, then the level's `sort_children_by`, sequenced siblings together with step numbers
- [x] Each goal's level icon and colours (SMART or not); completed goals in the completion colour with their date
- [x] "Age" and the due date, coloured soon and overdue, in the user's timezone
- [x] The mobile header as the web's: the fractal switcher, the session action (+ ADD SESSION, or the session in progress or paused), the five sections with the current one underlined, Settings and Exit
- [x] Works offline from the phone's copy
- [ ] Tree mode (the flow-tree canvas), and switching between modes
- [ ] The view options (hide completed, hide or fade inactive goals) and saved surface layouts
- [ ] Goal Detail natively (opens the web's for now)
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
- [ ] The query pane behind Show Filters: date ranges, sort, duration, activity and goal filters (opens the web's Sessions page for now)
- [ ] The heatmap, and choosing a day from it
- [ ] Wide layouts (768 pt and up: the sections side by side, the filters pane beside the list)

### Notes

From `pages/Notes.jsx` and `components/notes/` at phone width.

- [ ] Looks like mobile web: matches it side by side in `apple/scripts/parity-capture.sh` (type, spacing, colours, controls)
- [x] The count, then every note newest first, grouped by day ("Today ·", "Yesterday ·") in the user's timezone
- [x] Each note's type, kind badge, next-time pin label, time and markdown content
- [x] Editing and deleting a note, offline too (the web's queued requests)
- [ ] The filter sheet: search, saved filters, category, goal, activity and pinned filters, and the heatmap
- [ ] The context line (the session, goal or program day a note belongs to) and opening it
- [ ] Media attachments and video embeds
- [ ] Pinning a note to the next session or activity; editing a review's answers
