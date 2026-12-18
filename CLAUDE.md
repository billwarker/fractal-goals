Always check index.md at the beginning of a new project to get context on the project.

When creating implementation plans, always give me the plan in the planning mode so I can make inline edits to it.

With all plans, I want you to grade the existing database in regards to the plan (from F to S level grading). And then present me with a plan that would achieve an S+ ranking in terms of engineering quality, product usability, and overall quality.

After the plan has been confirmed, always save them as markdown files that are added into the /planning/ folder.

Cross-platform rule: every new feature ships on web desktop, web mobile and the native iPhone app together. Every
feature plan has a section for each of the three. Before finishing, `node apple/scripts/check-components.mjs --since
origin/main` must pass. It fails on any web component or ported web module this branch changes without the iPhone
following in the same branch. The iPhone may lag only with an acknowledgement in apple/parity-pending.json that gives
a reason, and `pending` entries expire after 14 days. `node apple/scripts/check-api-coverage.mjs` must also pass: every
API route is called by the iPhone app or declared web-only.

For iPhone app (apple/) work, follow "Components and the process for parity work" in apple/PARITY.md: build from the
component catalogue (apple/components.catalog.json), keep it current, and run apple/scripts/check-components.mjs.
