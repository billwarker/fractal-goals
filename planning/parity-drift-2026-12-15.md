# Parity drift found when the affected-parity job first ran to completion (2026-12-15)

The `parity-affected` job in Apple CI had never finished on `feat/device-sync-native-apps`: it timed out,
or was cancelled when an earlier job failed. Once it did finish, 45 surfaces scored below
`apple/surface-scores.json` (last recorded 2026-12-11). On review:

- **None came from the Session Detail, expanded chart, circuit picker, keyboard or sync work of 2026-12-14/15.**
  `session.progress` moved by 0.006 (noise); `session.progress-expanded` and `templates.add-circuit` pass
  locally.
- **About ten were CI timeouts**: the test server answers in 1–4 s on the shared runner while eight pages
  capture at once. `surface-recipes.mjs` now runs a recipe that failed once more on its own.
- **The rest were small pixel drift** (the extra "Split squats" activity from `parity-extras.mjs` behind
  modals, and similar), plus the three real gaps below. The baseline was re-recorded from a fresh local
  run (iPhone 17 Pro, both themes).

## Real gaps to close

1. **New Fractal (`selection.new-fractal#named`, 0.88 → 0.56)**: the iPhone sheet has no Goal Type section
   (Shuffle Colors, Shuffle Icons, SMART, the level ladder with colour swatches). Its Create button is
   purple; on the web it is the success green.
2. **Programs Days view (`programs.days-view` and its loading/error states, 0.90 → 0.78)**: the web scrolls
   the selected day into view and centres the date chip between the arrows, with a dot on the current week
   (`W3 •`). The iPhone stays at the top with the date chip at the left.
3. **Create Session start (`create-session#start`, 0.94 → 0.83)**: not yet examined.
