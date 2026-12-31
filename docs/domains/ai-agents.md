# In-app AI agent harness

The product feature that lets AI assistants propose changes. Rules for coding agents are in [AGENTS.md](../../AGENTS.md).

AI agent harness: [implementation plan](../../planning/ai-agent-harness.md) and
[production review with latest intent addendum](../../planning/ai-agent-harness-production-review-2026-09-20.md).
The current implementation contains delegated OAuth/MCP, reviewed proposal execution,
and a fully embedded, persistent chat shell backed by the gated provider worker.
The September 22 target replaces the handoff-first flow, removes manual entity-focus
selection, and supports reviewed create/update proposals across goals, sessions,
activities, metrics, programs, notes and templates, plus `set_goal_sequence` to order sibling goals. The agent discovers scoped context
automatically; users preview and accept an immutable proposal before domain writes occur.
Existing domain services remain canonical. Optional connectors have separate release
gates. The embedded vertical slice and local correctness fixes are implemented behind
feature flags; provider, browser, operations and deployment evidence remain release gates.
