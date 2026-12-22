# iPhone app rules

- The app matches mobile web in features and in look. Port the React component and its CSS; don't invent a design.
- Follow "Components and the process for parity work" in [PARITY.md](PARITY.md). Build from
  `components.catalog.json` and keep it current.
- Follow the web's breakpoints through `Viewport`. Check more than one width (360 and 390 points at least).
- Take sizes and colours from `ComponentSpecs`, `WebCSS` or tokens, not literals.
- Keep names and roles the same as the web's: the surface recipes find controls by them.
- Compare side by side (`apple/scripts/parity-capture.sh`) before calling a screen done.
- `FractalKit` also compiles for macOS in tests, so guard UIKit-only code with `#if canImport(UIKit)`.

Checks (from the repository root): `swift test --package-path apple/FractalKit`,
`node apple/scripts/check-components.mjs`, `check-parity.mjs`, `check-api-coverage.mjs`,
`check-native-literals.mjs`, `check-native-reuse.mjs`.

If other sessions have uncommitted work here, regenerate the catalogue and budgets in a clean worktree, or their
half-finished edits end up in your files.
