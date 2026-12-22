# Test rules

- Use `./run-tests.sh file <path>`: it creates and drops its own database. Never run two bare `pytest` processes
  against one database; each resets the other's data. Start PostgreSQL with `./run-tests.sh db-up`.
- Bug fixes start with a failing test and include the neighbouring boundary cases.
- Coverage, type and size limits only tighten. Never lower one to land a change.
- `tests/fixtures/` holds cases shared with JavaScript and Swift. Change every port together, then run
  `npm run check:fixtures` in `client/`.

## Browser tests (`client/e2e/`)

- They serve the built `client/dist`, not the dev server. Run `npm run build` first or you test an old bundle.
- `client/playwright.config.js` uses port 8012 and won't share it. If another session holds it, use a temporary
  config that spreads the base one and sets `use.baseURL`, `webServer.url` and
  `webServer.env.BROWSER_SERVER_PORT` to another port. Pass it with `--config=`, then delete it. Each server has its
  own database, so two can run at once.
