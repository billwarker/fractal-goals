# Web client foundations

Theme, brand, loading states, first run, shared layout and overlays.

- `client/src/utils/` owns API adapters, normalization, formatting, and pure view models.

## Theme and brand

Theme: `design-tokens.css` holds every colour with a dark (`:root`) and light (`[data-theme="light"]`,
WinClassic-based) value; `npm run check:contrast` gates both and the maintainability audit caps raw colour
literals. The preference (System / Light / Dark / Scheduled) resolves through `utils/themeSchedule.js`,
mirrored before first paint by `public/boot/shell.js` (shared fixture `tests/fixtures/theme_schedule_cases.json`),
lives per device in `theme-preference` and syncs to `user.preferences.appearance`. User-chosen goal colours
are stored once and adapted for the light theme by `utils/themeColors.js` inside `GoalLevelsContext`.

Brand: the logo is the twelve-point star in red on black, defined once in `brand/logoGeometry.js`.
`atoms/BrandMark` draws it in the app (Landing header), and `npm run brand:assets` writes the favicon,
apple-touch, PWA and OAuth-console icons from it into `public/` (committed). `index.html`'s boot shell
and `scripts/og-cover.svg` repeat the shapes; `brand/__tests__/brandAssets.test.js` keeps them all equal.
Static files are cached as immutable, so a changed icon needs a new `?v=` in `index.html` and the manifest.

## Loading states

Loading: every loading state is `components/common/LoadingState`, always the spinner (variants `page` /
`section` / `inline`, `error` + `onRetry`). It stays invisible for 200 ms, then shows; after 4 s it
says "Still loading…", or that the server may be waking up while `offline/serverWarmth.js` sees reads
waiting over 2.5 s (a Cloud Run cold start or a slow network). Suspense routes use `RouteFallback`. On
the app host, `index.html` paints a matching boot loader before the bundle (with a waking hint after
4 s from `public/boot/shell.js`) and `utils/appBootHandoff.js` removes it once React shows a loading
state or content. A timed-out request's reachability probe waits 30 s
(`COLD_START_PROBE_TIMEOUT_MS`), so a waking server isn't reported offline. The maintainability audit
rejects ad-hoc "Loading…" elements and the old `.loading-spinner` class.

## First run

First run: a signed-in user with no fractals sees the ordinary Selection page and starts with its
**New Fractal** card (`GoalModal`); there is no separate welcome flow. Selection's profile row has
Settings beside Logout (`AppRouter` passes the same opener the navigation header uses). The Getting
Started checklist (`onboarding_v1` flag) orders its steps explore → activity → session → SMART →
program, has "Show me" links, sits above the phone footer and celebrates once when complete.
`client/e2e/onboarding.spec.js` drives the first fractal with the fixture's `new_user_<project>` accounts.

## Shared layout and overlays

Programs, Sessions, Notes, and Analytics share `components/layout/MobilePageFooter.jsx` (a fixed,
portalled full-width footer button) and the `--mobile-page-footer-height` / `--mobile-sidebar-height`
tokens. Mobile openers leave the header; sheets sit above the footer. Page filter panes compose
`layout/ResponsiveSidePane.jsx` (inline on desktop, portalled sheet on mobile) with
`hooks/usePersistedPaneOpen.js`; `layout/BodyPortal.jsx` portals page-level modals. Detailed layout contracts:
[UI behaviour contracts](../../planning/ui-contracts-reference.md#mobile-page-footer-and-sidebars).

Portalled controls use the shared anchored-overlay positioner so headers and narrow work cards
cannot clip them. Each overlay retains outside-pointer dismissal, focus containment, Escape
focus restoration, and viewport-safe repositioning through scroll and resize.
