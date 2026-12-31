# The iPhone app

Structure, the cross-platform gate and keyboard handling. The parity process is in [PARITY.md](../../apple/PARITY.md).

The iPhone app (`apple/`, SwiftUI) matches mobile web screen by screen (`apple/PARITY.md`, ADR 0006). Its code is the
`apple/FractalKit` Swift package (`swift test` on any Mac): `FractalSync` keeps a GRDB mirror of the feed with a queue of
unsent changes laid over it, the same requests and op kinds as `client/src/offline/`; `FractalDomain` ports the rules in
`tests/fixtures/`; `FractalAPI` holds types generated from `docs/api/openapi.json` (`apple/scripts/generate-api.sh`);
`FractalDesign` reads `npm run export:tokens`. Screens not yet native are the bundled `client/dist` in a web view at
`app://localhost` (also in `CORS_ORIGINS`), where the app owns the sign-in (`ownsSession`, `session_token`).
`apple/App/project.yml` is generated with XcodeGen from `apple/Tools`. Plan: `planning/iphone-app-2026-11.md`.

## Cross-platform gate

Cross-platform gate (`planning/inheritance-and-flowtree-time-2026-12.md`, Phase 0): on pull requests and pre-push,
`apple/scripts/check-components.mjs --since <base>` fails when the branch changes a non-web-only web component (or a
CSS module it imports) without stamping the iPhone match (`client/scripts/parity-stamp.mjs`), or changes a web module
a Swift file cites as its source without touching that port. The only way around it is an acknowledgement for that
web fingerprint in `apple/parity-pending.json` (`pending`, which fails nightly after 14 days, or `no-visible-change`).
A new overlay or screen must also be named by a visual-sweep surface (`components`), so both web widths are captured.
`apple/scripts/check-api-coverage.mjs` requires every OpenAPI route to be called by FractalKit or declared web-only
(`apple/api-coverage.json`, whose baseline only shrinks). `npm run check:fixtures` fails when a shared fixture is stale.

## Keyboard

The iPhone keyboard is handled app-wide by `FractalUI/Primitives/KeyboardAssist.swift` (installed by
RootView). It publishes `visible`, which Session Detail uses to hide its Details/Progress dock. A tap
outside a text field ends editing. A focused field that would sit low is scrolled to 40% of the space
the keyboard leaves. An anchored pop-up (`fgDropdown`) moves up to stay over it. Metric fields use the decimal pad with the operator rail above it
(`metricKeyboard`'s MathKeys), so they have no separate ± button. Mobile web matches this on touch
screens: `client/src/hooks/useKeyboardAssist.js` is installed by AuthenticatedRoot and does the dock,
tap-to-dismiss and field position. MathKeyBar opens under a focused number field, with no toggle.
