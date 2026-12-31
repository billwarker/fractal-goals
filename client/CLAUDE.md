# Web client rules

- Read remote data through hooks and shared keys (`src/hooks/queryKeys.js`), never by calling the API in a component.
- Styles are CSS modules using `src/design-tokens.css` values, for light and dark. Raw colours are capped by an audit.
- Use what exists first: `components/atoms/`, `components/common/`, `components/layout/`.
- Loading states are always `components/common/LoadingState`.
- Menus are always `components/atoms/DropdownMenu`: it draws over the page, so nothing clips it.
- Ask `src/platform/` for anything that differs between a browser and a native shell.
- Check phone (768px and below) and desktop widths. Add each new page, modal or sheet to `e2e/sweep/manifest.js`.
- Pure-logic tests start with `// @vitest-environment node`.

Commands (in `client/`): `npm run lint`, `npm run typecheck`, `npm run check:maintainability`, `npm run check:unused`,
`npm run check:responsive`, `npm run test:related -- <files>`.

After changing components, measured styles or tokens, run `./run-tests.sh sync-generated`.
