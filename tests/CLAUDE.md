# Test rules

- Use `./run-tests.sh file <path>`: it creates and drops its own database. Never run two bare `pytest` processes
  against one database; each resets the other's data. Start PostgreSQL with `./run-tests.sh db-up`.
- Bug fixes start with a failing test and include the neighbouring boundary cases.
- Coverage, type and size limits only tighten. Never lower one to land a change.
- `tests/fixtures/` holds cases shared with JavaScript and Swift. Change every port together, then run
  `./run-tests.sh sync-generated`.

## Browser tests (`client/e2e/`)

- They serve the built `client/dist`, not the dev server. Without a fresh build you test an old bundle.
- `./run-tests.sh browser` builds first and picks a free port. For a single spec, run `npm run build`, then
  `npx playwright test <spec>`; if another session holds port 8012, set `BROWSER_SERVER_PORT` to a free one. Each
  server has its own database, so two can run at once.
